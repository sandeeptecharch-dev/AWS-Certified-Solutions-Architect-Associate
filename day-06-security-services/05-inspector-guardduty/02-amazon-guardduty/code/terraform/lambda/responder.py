"""GuardDuty responder: isolate a hacked EC2 instance and keep the evidence.

Order matters: tag -> swap to the empty security group -> snapshot the disks.
It never terminates anything: a terminated instance is lost evidence.
Safety: DRY_RUN is on by default, and only instances tagged AutoIsolate=true are touched.
"""
import json
import os


def plan(event, instance, quarantine_sgs):
    """Decide what to do. Returns (action, reason). Pure function, easy to test."""
    detail = event["detail"]
    additional = detail.get("service", {}).get("additionalInfo", {}) or {}
    if additional.get("sample"):
        return "SKIP", "sample finding"
    if instance is None:
        return "SKIP", "instance not found (already terminated?)"
    tags = {t["Key"]: t["Value"] for t in instance.get("Tags", [])}
    if tags.get("AutoIsolate") != "true":
        return "SKIP", "instance is not tagged AutoIsolate=true: page a human"
    if tags.get("SecurityStatus") == "quarantined":
        return "SKIP", "already quarantined"
    if instance.get("VpcId") not in quarantine_sgs:
        return "SKIP", f"no quarantine security group in {instance.get('VpcId')}"
    return "ISOLATE", detail["type"]


def isolate(ec2, instance, sg_id, finding_id):
    """Tag, cut the network, snapshot every EBS volume. Returns the snapshot IDs."""
    iid = instance["InstanceId"]
    old_sgs = " ".join(g["GroupId"] for g in instance.get("SecurityGroups", []))
    ec2.create_tags(Resources=[iid], Tags=[
        {"Key": "SecurityStatus", "Value": "quarantined"},
        {"Key": "OriginalSecurityGroups", "Value": old_sgs[:256]},
        {"Key": "GuardDutyFinding", "Value": finding_id},
    ])
    # Works for instances with one network interface; multi-ENI instances need a change per ENI.
    ec2.modify_instance_attribute(InstanceId=iid, Groups=[sg_id])
    snapshots = []
    for mapping in instance.get("BlockDeviceMappings", []):
        snap = ec2.create_snapshot(
            VolumeId=mapping["Ebs"]["VolumeId"],
            Description=f"Evidence {iid} GuardDuty {finding_id}",
            TagSpecifications=[{"ResourceType": "snapshot", "Tags": [
                {"Key": "Project", "Value": "shopfast-lab115"},
                {"Key": "Evidence", "Value": iid},
            ]}],
        )
        snapshots.append(snap["SnapshotId"])
    return snapshots


def find_instance(ec2, instance_id):
    found = ec2.describe_instances(Filters=[{"Name": "instance-id", "Values": [instance_id]}])
    for reservation in found["Reservations"]:
        for instance in reservation["Instances"]:
            return instance
    return None


def handler(event, _context, ec2=None):
    if ec2 is None:
        import boto3  # imported here so the logic can be tested without boto3
        ec2 = boto3.client("ec2")

    detail = event["detail"]
    result = {"finding": detail["id"], "type": detail["type"], "severity": detail["severity"]}
    instance_id = (detail.get("resource", {}).get("instanceDetails") or {}).get("instanceId")
    if not instance_id:
        result.update(action="SKIP", reason="not an EC2 finding")
    else:
        sgs = json.loads(os.environ.get("QUARANTINE_SGS", "{}"))
        instance = find_instance(ec2, instance_id)
        action, reason = plan(event, instance, sgs)
        result.update(instance=instance_id, action=action, reason=reason)
        if action == "ISOLATE":
            if os.environ.get("DRY_RUN", "true") != "false":
                result["action"] = "DRY_RUN_ISOLATE"
            else:
                result["snapshots"] = isolate(ec2, instance, sgs[instance["VpcId"]], detail["id"])
    print(json.dumps(result))
    return result

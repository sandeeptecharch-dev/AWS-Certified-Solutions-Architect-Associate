# S3 Event Notifications and EventBridge

**S3 Event Notifications** tell another service when something happens in your bucket, such as a file upload or delete. **Amazon EventBridge** does the same job, with smarter filters and many more destinations.

Related notes: [s3-replication.md](s3-replication.md), [s3-lifecycle.md](s3-lifecycle.md), [amazon-macie.md](amazon-macie.md)

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. S3 Event Notifications](#2-s3-event-notifications)
- [3. S3 with EventBridge](#3-s3-with-eventbridge)
- [4. Which one to choose?](#4-which-one-to-choose)
- [5. Production example: customer invoices](#5-production-example-customer-invoices)
- [6. Common mistakes](#6-common-mistakes)
- [7. Quick revision](#7-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of a doorbell.

| At home | In AWS |
|---|---|
| You keep opening the door to check for a parcel | **Polling:** your code keeps asking S3 if there is a new file |
| The doorbell rings when a parcel arrives | **S3 Event Notifications** |
| A receptionist reads the label and sends each parcel to the right person | **EventBridge** |

## 2. S3 Event Notifications

### Common events

| Event | When it happens |
|---|---|
| `s3:ObjectCreated:*` | A file is uploaded or copied |
| `s3:ObjectRemoved:*` | A file is deleted, or a delete marker is added |
| `s3:ObjectRestore:Completed` | A Glacier file is ready to read |
| `s3:LifecycleExpiration:*` | A lifecycle rule deletes a file |
| `s3:Replication:OperationFailedReplication` | A file fails to replicate |

### Destinations

| Destination | Use it to | Example |
|---|---|---|
| **Lambda** | Run code | Make a thumbnail when a photo is uploaded |
| **SQS** | Queue work | Process 10,000 invoices steadily |
| **SNS** | Tell many subscribers | Email the team and start a job |

- The destination must be in the **same Region** as the bucket.
- **FIFO** queues and topics are not supported. To reach an SQS FIFO queue, go through EventBridge.
- You can filter by **prefix** (`images/`) and **suffix** (`.jpg`).

### Example: run Lambda for each new photo

Save this as `notification.json`:

```json
{
  "LambdaFunctionConfigurations": [
    {
      "Id": "make-thumbnail",
      "LambdaFunctionArn": "arn:aws:lambda:ap-south-1:111122223333:function:make-thumbnail",
      "Events": ["s3:ObjectCreated:*"],
      "Filter": {
        "Key": {
          "FilterRules": [
            { "Name": "prefix", "Value": "images/" },
            { "Name": "suffix", "Value": ".jpg" }
          ]
        }
      }
    }
  ]
}
```

```bash
# 1. Allow S3 to run the function
aws lambda add-permission --function-name make-thumbnail \
  --statement-id allow-s3 --action lambda:InvokeFunction \
  --principal s3.amazonaws.com \
  --source-arn arn:aws:s3:::awswithsandeep --source-account 111122223333

# 2. See the current settings first
aws s3api get-bucket-notification-configuration --bucket awswithsandeep

# 3. Apply the new settings
aws s3api put-bucket-notification-configuration --bucket awswithsandeep \
  --notification-configuration file://notification.json
```

> **Warning:** step 3 **replaces all existing notification settings** on the bucket, including the EventBridge setting. Include everything you want to keep in the file.

## 3. S3 with EventBridge

You turn it on once for the bucket. S3 then sends all its EventBridge events there, and your **rules** decide where each one goes.

```text
                                   ┌─ Rule 1 --> Step Functions
S3 bucket --> EventBridge (bus) ---┼─ Rule 2 --> SNS
                                   └─ Rule 3 --> SQS FIFO queue
```

To turn it on, add this line to `notification.json` next to your other settings, then apply the file again:

```json
{
  "EventBridgeConfiguration": {}
}
```

It takes around five minutes to take effect.

### Example rule: only invoices over 100 MB

```json
{
  "source": ["aws.s3"],
  "detail-type": ["Object Created"],
  "detail": {
    "bucket": {
      "name": ["awswithsandeep"]
    },
    "object": {
      "key": [{ "prefix": "invoices/" }],
      "size": [{ "numeric": [">", 104857600] }]
    }
  }
}
```

Size is in bytes, so 104,857,600 means 100 MB (100 × 1024 × 1024).

EventBridge can also filter by wildcard (such as `invoices/*.pdf`), who made the request, and which API was used.

### Event names are different

| Happening | S3 Event Notifications | EventBridge |
|---|---|---|
| File uploaded | `s3:ObjectCreated:*` | `Object Created` |
| File deleted | `s3:ObjectRemoved:*` | `Object Deleted` |
| Glacier file ready | `s3:ObjectRestore:Completed` | `Object Restore Completed` |
| Replication failed | `s3:Replication:OperationFailedReplication` | Not in the AWS list of EventBridge events |

For replication failures, use S3 Event Notifications.

## 4. Which one to choose?

| | S3 Event Notifications | EventBridge |
|---|---|---|
| Destinations | Lambda, SQS, SNS | Those three, plus Step Functions, ECS tasks, SQS FIFO and more |
| Filters | Prefix and suffix | Also size, wildcards and other event details |
| Same event to several targets | Use SNS to fan out | Built in |
| Archive and replay | No | Yes |
| Extra charge for events | No, you pay only for the destination service | Yes, a small charge per event |

> **Cost note:** AWS's launch post for this feature (2021) gave $1 per million events. Check the [EventBridge pricing page](https://aws.amazon.com/eventbridge/pricing/) before planning costs. Archive and replay cost extra.

**Easy rule:** for one simple action, use S3 Event Notifications. For several targets, detailed filters or replay, use EventBridge.

## 5. Production example: customer invoices

A customer uploads `invoices/dec.pdf` to `awswithsandeep`:

1. S3 sends an `Object Created` event to EventBridge.
2. Rule 1 matches every invoice and starts a Step Functions workflow to read it.
3. Rule 2 matches only files over 100 MB and alerts the team through SNS.

## 6. Common mistakes

| Mistake | What to do |
|---|---|
| **Endless loop:** Lambda saves its output to the same bucket and triggers itself again | Use a separate output bucket, or a prefix filter that doesn't include the output folder |
| **Missing permission** | The Lambda, SQS or SNS policy must allow S3 to use it. With EventBridge, the rule needs permission to reach its target |
| **Duplicates:** an event can arrive more than once | Write code that can safely handle the same event twice |
| **Wrong order:** events can arrive out of order | For the same file, compare the `sequencer` value. The greater one happened later |
| **File not found** in Lambda when the name has spaces | S3 Event Notifications URL-encode the key (`red flower.jpg` becomes `red+flower.jpg`). Decode it first |
| **Expecting instant delivery** | Events usually arrive in seconds, but can take a minute or longer |

## 7. Quick revision

- **S3 Event Notifications** go to Lambda, SQS or SNS.
- **EventBridge** adds more targets, better filters, and archive and replay.
- **FIFO queue** means you need EventBridge.
- **Events** can repeat or arrive out of order.
- **Never** let Lambda write to the same place that triggers it.
- **Applying settings** replaces the old ones.

## References

- [S3 Event Notifications](https://docs.aws.amazon.com/AmazonS3/latest/userguide/EventNotifications.html)
- [Event types and destinations](https://docs.aws.amazon.com/AmazonS3/latest/userguide/notification-how-to-event-types-and-destinations.html)
- [Using EventBridge with S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/EventBridge.html)
- [EventBridge filter operators](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-create-pattern-operators.html)
- [S3 and EventBridge launch post](https://aws.amazon.com/blogs/aws/new-use-amazon-s3-event-notifications-with-amazon-eventbridge/)

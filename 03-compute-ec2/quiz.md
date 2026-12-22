# Day 3 Quiz: Amazon EC2

12 exam-style questions. Answer first, then open the box to check. Target: **10/12**.

---

**1.** A company runs a batch job that processes images every night. Jobs can be restarted if a server is lost. Which purchasing option is the most cost-effective?

A. On-Demand · B. Reserved Instances · C. Spot Instances · D. Dedicated Hosts

<details><summary>Answer</summary>

**C.** Fault-tolerant, restartable, flexible timing = **Spot**, up to 90% off. The standby car can be recalled with a 2-minute warning, and the job just restarts.
</details>

---

**2.** A database server will run 24/7 for the next 3 years on the same instance type. The company wants the biggest discount. What should it buy?

A. On-Demand · B. Standard Reserved Instance, 3 years, All Upfront · C. Spot · D. Convertible RI, 1 year, No Upfront

<details><summary>Answer</summary>

**B.** Steady, known, long-term = **Standard RI** (or an EC2 Instance Savings Plan). **3 years + All Upfront** gives the largest discount. Spot would be interrupted; convertible and no-upfront give less.
</details>

---

**3.** A company must move software licensed **per physical CPU core** to AWS. Which option lets it use its existing licences?

A. Dedicated Instances · B. Dedicated Hosts · C. Spot · D. Capacity Reservation

<details><summary>Answer</summary>

**B.** Only a **Dedicated Host** shows sockets and cores and gives host-level control, so **BYOL** per-socket/per-core licensing works. A Dedicated Instance is single-tenant hardware but with no host visibility.
</details>

---

**4.** Users get **"connection timed out"** when opening a website on a new EC2 instance. What is the most likely cause?

A. Apache is not running · B. The security group has no inbound rule for port 80/443 · C. The AMI is wrong · D. The instance has no IAM role

<details><summary>Answer</summary>

**B.** A **timeout** means traffic is dropped, usually by a **security group**. If the app were down you would get **connection refused** (fast).
</details>

---

**5.** Which statement about security groups is **true**?

A. They support allow and deny rules · B. They are stateless, so you need outbound rules for replies · C. They can reference another security group as a source · D. Changes need an instance reboot

<details><summary>Answer</summary>

**C.** Security groups are **allow-only**, **stateful**, apply changes **immediately**, and can use **another security group** as the source (e.g. "port 3306 from `app-sg`").
</details>

---

**6.** A three-tier app must allow database access **only from the application servers**, which scale in and out. What is the best rule on the database security group?

A. Allow 3306 from 0.0.0.0/0 · B. Allow 3306 from each app server's private IP · C. Allow 3306 from the application tier's security group · D. Use a network ACL deny rule for everyone else

<details><summary>Answer</summary>

**C.** Referencing the **app tier's security group** covers every app instance, including new ones from Auto Scaling, with no IP lists to maintain.
</details>

---

**7.** New instances take 10 minutes to become ready because user data installs many packages at boot. How do you make them ready faster?

A. Use a bigger instance type · B. Create a golden AMI with the packages pre-installed · C. Move the script to the instance metadata · D. Use Spot Instances

<details><summary>Answer</summary>

**B.** **Bake** slow, stable software into a **golden AMI** (optionally automated with **EC2 Image Builder**) and keep user data for small per-instance settings.
</details>

---

**8.** A company wants a golden AMI from its shared-services account to be usable by **every account in its AWS Organization**, including future accounts. What should it do?

A. Make the AMI public · B. Copy the AMI into each account · C. Add the organization ARN to the AMI's launch permissions · D. Share the instance's key pair

<details><summary>Answer</summary>

**C.** Share via **launch permissions** with the **organization (or OU) ARN**. New accounts get access automatically; making it public exposes it to everyone.
</details>

---

**9.** An AMI is encrypted with the **AWS managed key** (`aws/ebs`). The team tries to share it with another account and fails. What is the fix?

A. Share the AWS managed key · B. Copy the AMI and re-encrypt it with a customer managed KMS key, grant the other account use of that key, then share · C. Make the AMI public · D. Disable encryption on the existing snapshot

<details><summary>Answer</summary>

**B.** AMIs encrypted with the **AWS managed key cannot be shared**, and its key policy can't be changed. Copy with a **customer managed key**, allow the target account in the key policy, then share.
</details>

---

**10.** A user data script was changed on a **stopped** instance, which was then started. The new commands did not run. Why?

A. User data runs only on the first boot by default · B. User data needs IMDSv1 · C. The script must be under 1 KB · D. User data runs only on Windows

<details><summary>Answer</summary>

**A.** By default **cloud-init runs user data once, on the first boot**, as root. Stop/start does not run it again.
</details>

---

**11.** An instance is stopped and started. What changes?

A. The private IP address · B. The instance ID · C. The auto-assigned public IP address · D. The data on the EBS root volume

<details><summary>Answer</summary>

**C.** The **auto-assigned public IPv4** changes on stop/start. Private IP, instance ID and EBS data stay. For a fixed public IP, use an **Elastic IP**.
</details>

---

**12.** Which instance family fits an **in-memory cache** with a very large working set?

A. C (compute optimised) · B. R (memory optimised) · C. I (storage optimised) · D. T (burstable)

<details><summary>Answer</summary>

**B.** **R** = **R**AM. Remember **T-M-C-R-I-G**: Tiny bursts, Main, Compute, RAM, I/O, Graphics.
</details>

---

## Score
- **11-12:** ready for EC2 questions on the exam
- **8-10:** re-read the purchasing options and security group parts of the notes
- **under 8:** redo Labs 2 and 3, then try again tomorrow

---

**Day 3 reading path:** ← [Step 5: Lab 4](lab-04-golden-ami-and-sharing.md) · [Overview](README.md) · Done! 🎉

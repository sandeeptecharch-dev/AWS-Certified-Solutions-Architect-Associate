# Day 1 Quiz: Getting Started with AWS

12 exam-style questions. Answer first, then open the box to check. Target: **10/12**.

---

**1.** A healthcare company in Germany must keep patient data inside the country by law. What should drive their Region choice first?

A. Lowest price · B. Data residency / compliance · C. Number of AZs · D. Newest services

<details><summary>Answer</summary>

**B.** Legal requirements come first. If the law says "data stays in Germany", pick a German Region (Frankfurt, `eu-central-1`) even if another Region is cheaper.
</details>

---

**2.** An app must survive the failure of a single data centre with minimal downtime. What is the simplest design?

A. Deploy in one AZ with bigger servers · B. Deploy across multiple AZs in one Region · C. Use an Edge Location · D. Use Outposts

<details><summary>Answer</summary>

**B.** Multiple AZs = **high availability**. Multiple Regions is for surviving a whole-Region outage (disaster recovery).
</details>

---

**3.** Why can AWS run **synchronous** replication between AZs?

<details><summary>Answer</summary>

AZs in a Region are close together (within about **100 km**) and joined by low-latency private fibre, so a write can reach both copies almost instantly.
</details>

---

**4.** Your `us-east-1a` and your colleague's `us-east-1a` (different accounts)...

A. Are always the same physical AZ · B. May be different physical AZs · C. Are always different · D. Do not exist

<details><summary>Answer</summary>

**B.** AZ **names** are mapped per account. Compare **AZ IDs** (e.g. `use1-az1`) to know if it is the same physical AZ.
</details>

---

**5.** A gaming company needs single-digit millisecond latency for players in Los Angeles, but the nearest Region is Oregon. What should they use?

A. CloudFront · B. Local Zone · C. Outposts · D. Another Region

<details><summary>Answer</summary>

**B. Local Zone** (e.g. `us-west-2-lax-1`). It places compute in the metro city, close to users.
</details>

---

**6.** An AR app for 5G phones needs traffic to stay inside the mobile carrier's network. Which option fits?

<details><summary>Answer</summary>

**AWS Wavelength Zones.** Compute sits inside the telecom's 5G network, so traffic never leaves the carrier network.
</details>

---

**7.** Can you launch an EC2 instance in an Edge Location?

<details><summary>Answer</summary>

**No.** Edge Locations cache content (CloudFront) and route traffic (Global Accelerator, Route 53). You run apps in Regions/AZs, Local Zones, Wavelength Zones or Outposts.
</details>

---

**8.** A factory must process data on-site (it cannot leave the building) but wants the same AWS APIs and tools. What should they use?

<details><summary>Answer</summary>

**AWS Outposts.** AWS installs and manages a rack in your own facility.
</details>

---

**9.** Which of these is a **global** service? (pick 2)

A. EC2 · B. IAM · C. RDS · D. Route 53 · E. Lambda

<details><summary>Answer</summary>

**B and D.** IAM and Route 53 are global. EC2, RDS and Lambda are regional.
</details>

---

**10.** Which are good practices for the root user? (pick 2)

A. Use it daily for admin work · B. Enable MFA · C. Create access keys for scripts · D. Use it only for root-only tasks

<details><summary>Answer</summary>

**B and D.** Never create root access keys, and do daily work with IAM identities.
</details>

---

**11.** Under the Shared Responsibility Model, who patches the **guest operating system** on an EC2 instance?

<details><summary>Answer</summary>

**The customer.** AWS secures the physical data centre, hardware and hypervisor ("security **of** the cloud"). You secure what you put **in** the cloud.
</details>

---

**12.** A student wants an email alert as soon as their account starts costing money. What should they set up?

A. CloudTrail · B. AWS Budgets (zero-spend budget) · C. Route 53 · D. Trusted Advisor

<details><summary>Answer</summary>

**B. AWS Budgets.** The "zero spend" template emails you the moment spend goes above $0.01.
</details>

---

### Score
- **11-12:** Ready for the next section
- **8-10:** Re-read the Exam tips and Common traps in the [notes](../../sections/01-getting-started.md)
- **Below 8:** Redo Lab 2 and read the notes again

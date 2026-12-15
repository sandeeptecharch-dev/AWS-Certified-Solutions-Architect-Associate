Day 4 of "Learn AWS with me" 🏙️
EC2 Advanced, in real production

EC2 is the city's car rental garage. Today: what real systems hang off and around the car.

🧳 EBS = luggage trailer
An online store's PostgreSQL data sits on an EBS volume, so a stop loses nothing. gp3 for most apps, io2 Block Express for a payments ledger.

📸 Snapshots = photocopies in the archive
Every night, AWS Backup snapshots the DB volume and copies it to a second Region. Bad deploy? Restore in minutes.

🧤 Instance store = glovebox
Kafka and Cassandra nodes use local NVMe for millions of IOPS. Safe only because data is replicated. Lost on stop.

🗄️ EFS = shared warehouse
6 WordPress servers in 3 AZs behind a load balancer mount one EFS, so an upload on one shows on all.

🅿️ Placement groups
Cluster: weather models on MPI with EFA, lowest latency
Spread: critical DB nodes on separate racks (max 7 per AZ)
Partition: big Kafka or HDFS clusters, rack-aware

🔖 Elastic IP = number plate
A partner's firewall allows one IP, so the SFTP server keeps an Elastic IP. Idle ones still cost money.

📶 ENI = SIM card
A licence server tied to a MAC fails over by moving its ENI to a standby in the same AZ.

⏸️ Hibernate
Dev servers with a 20-minute cache warm-up hibernate at night and wake up warm.

🔢 IMDSv2
Its token step blocks the SSRF attack that leaked EC2 role keys in a well-known 2019 bank breach.

🛠️ Try it free in CloudShell:
aws ec2 describe-volumes --filters Name=status,Values=available
Every result is a volume you pay for that isn't attached.

Full practice pack: 4 labs, 12 scripts and a 12-question quiz. Comment "DAY4" and I'll share it 👇

#AWS #SAAC03 #EC2 #EBS #LearnAWSWithMe #CloudComputing

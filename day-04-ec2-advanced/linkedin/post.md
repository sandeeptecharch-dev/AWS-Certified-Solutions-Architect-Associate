Day 4 of "Learn AWS with me" 🏙️
EC2 Advanced: storage, parking, plates and pausing

Imagine AWS as a city. EC2 is the city's car rental garage. Today is about everything you hang off and around the rented car.

🧳 EBS volume = a luggage trailer
Hitch it to one car. It stays in its district (one Availability Zone). You pay for its size even when the car is parked.

📸 Snapshot = a photocopy in the city archive
Rebuild the trailer in any AZ, or copy it to another Region. It's also how you add a lock (encryption) to an old trailer.

🧤 Instance store = the glovebox
Fastest storage there is, built into the car. Survives a reboot, emptied when the car goes back to the lot (stop or terminate).

🗄️ EFS = the shared warehouse at the depot
Many cars, from many districts, use the same shelves at once. Linux, NFS, port 2049, pay for what you store.

Pick the trailer: gp General, io Intense, st Streaming, sc Sleepy
gp3 = everyday default · io2 = critical databases, huge IOPS · st1 = big sequential data · sc1 = cold and cheap
SSD can boot. HDD can't.

🅿️ Park the cars: Huddle, Scatter, Rows
Cluster = huddle in one AZ for the fastest network (HPC)
Spread = every car on different hardware, max 7 per AZ
Partition = separate rows of racks for Kafka, Cassandra, HDFS

🔖 Elastic IP = your personalised number plate
Keeps the same public IP through stop and start. Costs money even sitting in a drawer.

📶 ENI = the car's SIM card
Move it to a spare car in the same AZ and the IP, MAC and plate come with it.

⏸️ Hibernate = pause with the engine warm
RAM is saved to the encrypted root volume and comes back exactly as it was. Turn it on at launch.

🔢 IMDSv2 = the info screen that needs a PIN
Protects your instance role credentials from SSRF.

Exam cues 🎯
"Cheapest SSD boot volume" → gp3
"Highest IOPS database" → io2 Block Express
"Shared files across AZs" → EFS
"Temporary data, millions of IOPS" → instance store
"Move a volume to another AZ" → snapshot, then restore
"Low-latency HPC" → cluster placement group + EFA
"Critical servers must not fail together" → spread placement group
"Keep in-memory state across a stop" → hibernate

🛠️ Try it today (free, read-only, in AWS CloudShell):
aws ec2 describe-volumes --filters Name=status,Values=available --query "Volumes[].[VolumeId,Size,VolumeType]"
Any result is a trailer you pay for that isn't hitched to anything.

My full practice pack for today is ready: 4 labs, an EBS snapshot and restore script, an EFS setup across AZs, ENI failover, a hibernate demo, an EBS cost report, an Elastic IP audit and a 12-question quiz. Comment "DAY4" and I'll share it.

Trailer, glovebox or warehouse: which one did you mix up when you started? Tell me in the comments 👇

#AWS #AWSCertified #SAAC03 #SolutionsArchitect #CloudComputing #EC2 #EBS #LearnAWSWithMe #CloudLearning #DevOps

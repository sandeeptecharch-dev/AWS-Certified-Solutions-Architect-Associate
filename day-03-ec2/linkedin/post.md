Day 3 of "Learn AWS with me" 🏙️
Amazon EC2 (Elastic Compute Cloud)

Imagine AWS as a city. When you need a server, you don't buy one. You go to the city's car rental garage, pick a car, and pay only while you drive. That garage is EC2.

🚗 Instance = a rented car
A virtual server in one Availability Zone. Billed per second while it runs.

🏭 AMI = the factory build
The OS plus any software already fitted. Two cars from the same build come out identical.

🧾 User data = the valet's checklist
A script that runs once, on the first boot, as root. "Install the web server, write the home page."

💂 Security group = the guard at the door
Allow rules only. Stateful: if a guest is let in, the reply walks back out. Best trick: "let in anyone wearing the app-server badge" (reference another security group).
Timed out? The guard ignored you. Refused? You got in, but nobody is home.

🚙 Pick the car: T-M-C-R-I-G
T = tiny bursts · M = main/balanced · C = compute · R = RAM · I = I/O storage · G = graphics/GPU

💳 Pick how you pay: Taxi, Pledge, Lease, Standby, Garage, Booking
🚕 On-Demand = taxi meter, no commitment
🤝 Savings Plans = "I'll spend $X an hour" for 1 or 3 years, up to 72% off
📝 Reserved Instances = 1 or 3 year lease, up to 72% off
⏱️ Spot = cheap standby car, up to 90% off, can be recalled with a 2-minute warning
🏢 Dedicated Host = the whole garage, for bring-your-own licences
🅿️ Capacity Reservation = a booked parking spot in one AZ

✨ Golden AMI: bake vs bootstrap
Bake the slow, stable things (packages, agents, hardening) into your own AMI. Bootstrap the small per-server things with user data. Boots in seconds, not minutes.
Share it with another account, an OU or your whole organization through launch permissions. Encrypted? Use a customer managed KMS key, never the AWS managed one.

Exam cues 🎯
"Batch job, can be interrupted, cheapest" → Spot
"Steady 24/7 for 3 years" → Reserved or Savings Plan
"Per-core licences" → Dedicated Host
"Instances slow to boot because they install software" → Golden AMI
"Database only reachable from the app tier" → source = app security group
"Same AMI in another Region" → copy it, AMIs are regional

🛠️ Try it today (free, read-only, in AWS CloudShell):
aws ec2 describe-instance-types --filters Name=free-tier-eligible,Values=true --query "InstanceTypes[].InstanceType"
That's every free tier eligible car model in your Region.

My full practice pack for today (4 labs, an Amazon Linux 2023 web server user-data script, a security group auditor, Spot price checker, golden AMI and AMI sharing scripts, and a 12-question quiz) is ready. Comment "DAY3" and I'll share it.

Taxi, lease or standby car: which one does your team use most? Tell me in the comments 👇

#AWS #AWSCertified #SAAC03 #SolutionsArchitect #CloudComputing #EC2 #LearnAWSWithMe #CloudLearning #DevOps

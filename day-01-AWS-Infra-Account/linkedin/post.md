Day 1 of "Learn AWS with me" 🏙️
Getting Started with AWS

Imagine AWS as a city you are about to build in. Before you build anything, you need to know the map.

🌍 Region = a city
A real place in the world (Mumbai, Virginia, Frankfurt) where AWS groups its data centres. Each has a code, like ap-south-1.

🏘️ Availability Zone = a neighbourhood
Every Region has at least 3 AZs. Each has its own power, cooling and security, sits kilometres apart from the others, but stays within ~100 km so data can be copied in real time. One floods, the others keep running.

🎟️ AZ Name vs AZ ID (a favourite exam trick)
Your "ap-south-1a" may not be my "ap-south-1a". AWS shuffles the names per account so everyone doesn't crowd the first one. The AZ ID (aps1-az1) is the real, fixed location. Like a cinema ticket that says "Hall 1" while the real hall number is printed underneath.

Going closer to users:
🏬 Local Zone = a branch office in your suburb (single-digit ms latency for one city)
🚉 Wavelength Zone = a food stall inside the railway station (AWS inside the 5G network)
🏪 Edge Location = a neighbourhood kiosk (caches content for CloudFront, no apps here)
🏢 Outposts = an AWS counter inside your own building (AWS on-premises)

🔑 Your AWS account = your own house
The root user is the master key. Turn on MFA on day one, never create root access keys, and set a zero-spend budget so a surprise bill never finds you.

How to pick a Region? Remember LDDPS:
Latency · Data residency · Disaster recovery · Pricing · Service availability

Exam cues 🎯
"Data must stay in the country" → a Region in that country
"Highly available" → multiple AZs
"5G ultra-low latency" → Wavelength
"AWS in my own data centre" → Outposts
"Same AZ across two accounts" → use the AZ ID

🛠️ Try it today (free, read-only, in AWS CloudShell):
aws ec2 describe-availability-zones --query "AvailabilityZones[].[ZoneName,ZoneId]" --output table
Compare your output with a friend's. Same names, different IDs?

My full practice pack for today (notes, CLI lab, scripts and a 12-question quiz) is ready. Comment "DAY1" and I'll share it.

Which Region is closest to you? Tell me in the comments 👇

#AWS #AWSCertified #SAAC03 #SolutionsArchitect #CloudComputing #LearnAWSWithMe #CloudLearning

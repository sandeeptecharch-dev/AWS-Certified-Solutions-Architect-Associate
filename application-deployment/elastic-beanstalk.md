# AWS Elastic Beanstalk

Elastic Beanstalk runs your web application without you building the servers by hand. You upload your code, and it creates the EC2 instances, load balancer, Auto Scaling and monitoring for you. You can still see and change all of them in your account.

This kind of service is called **Platform as a Service (PaaS)**.

Related notes: [amazon-route-53.md](amazon-route-53.md), [amazon-s3.md](amazon-s3.md)

> Checked against the AWS docs in December 2026.

## Contents

- [1. Why it is used](#1-why-it-is-used)
- [2. Main parts](#2-main-parts)
- [3. How it works](#3-how-it-works)
- [4. Standard and Cluster mode](#4-standard-and-cluster-mode)
- [5. Web server and worker tiers](#5-web-server-and-worker-tiers)
- [6. Deployment policies](#6-deployment-policies)
- [7. Blue/green deployment](#7-bluegreen-deployment)
- [8. Settings and customization](#8-settings-and-customization)
- [9. Database](#9-database)
- [10. Health and platform updates](#10-health-and-platform-updates)
- [11. Try it with the EB CLI](#11-try-it-with-the-eb-cli)
- [12. Production example: a shopping app](#12-production-example-a-shopping-app)
- [13. Cost](#13-cost)
- [14. When to choose something else](#14-when-to-choose-something-else)
- [15. Common mistakes](#15-common-mistakes)
- [16. Quick revision](#16-quick-revision)
- [References](#references)

## 1. Why it is used

| Without Beanstalk, you | With Beanstalk |
|---|---|
| Create EC2, load balancer and Auto Scaling yourself | It creates them |
| Install Python, Java or Node.js on every server | The platform has it ready |
| Write your own deployment scripts | Pick a deployment policy |
| Set up health monitoring | Built in |

It is like renting a furnished flat. You bring your things (the code), and the furniture (the servers) is already there.

**What you still own:** your code, your settings, your data and your AWS bill.

It supports Go, Java, .NET, Node.js, PHP, Python, Ruby and Docker.

## 2. Main parts

| Part | Meaning | Example |
|---|---|---|
| **Application** | The folder that holds everything | `shop` |
| **Application version** | One uploaded copy of your code, stored in S3 | `v25` |
| **Environment** | The running servers for one version | `shop-dev`, `shop-prod` |
| **Platform** | The operating system plus the language | Python 3.14 on Amazon Linux 2023 |
| **Environment tier** | The type of work: web server or worker | Web server |
| **Configuration** | The settings of an environment | Instance type, number of servers |

One environment runs **one version at a time**. One application can have many environments.

## 3. How it works

```text
1. You upload the code (a zip file, or the EB CLI does it)
2. Beanstalk stores it in S3 as a version
3. It creates the environment: EC2, load balancer, Auto Scaling, security groups
4. It deploys your code on every instance
5. You get a URL ending in elasticbeanstalk.com
6. It watches the health and adds or removes instances
```

An environment can be one of two types:

| Type | What you get | Use it for |
|---|---|---|
| **Single instance** | One EC2 instance, no load balancer | Dev, practice |
| **Load balanced** | Load balancer and Auto Scaling | Production |

## 4. Standard and Cluster mode

AWS added **Cluster mode** in September 2026, so older courses don't mention it.

| | Standard | Cluster |
|---|---|---|
| Runs on | EC2 | Amazon EKS (Kubernetes), managed for you |
| Servers | Each environment has its own | Many apps share one cluster |
| You give it | Code for a platform | Code, a Dockerfile or a container image |
| Good for | One or a few apps, Windows apps | Many apps, to share the cost |
| Deployment choices | All five policies in section 6 | All at once (`Recreate`) or rolling |

**The rest of this note is about Standard mode**, which is what courses usually teach.

## 5. Web server and worker tiers

| | Web server | Worker |
|---|---|---|
| Gets work from | Users, over HTTP | An SQS queue |
| Used for | Websites and APIs | Slow background jobs |
| Example | Show the product page | Send the order email, make the invoice PDF |

```text
Customer --> Web environment --> SQS queue --> Worker environment --> email, invoice
```

How the worker works:

1. A small program from AWS, the **SQS daemon**, runs on each worker instance.
2. It reads a message and sends it to your app as an HTTP POST on `localhost`.
3. Your app answers **200 OK**, and the daemon deletes the message.
4. If your app gives any other answer, the message goes back to the queue and is tried again.
5. After too many tries (10 by default), it moves to the **dead-letter queue**.

For scheduled jobs, add a `cron.yaml` file to the worker's code:

```yaml
version: 1
cron:
  - name: "daily-sales-report"
    url: "/reports/daily"
    schedule: "0 23 * * *"
```

This calls `/reports/daily` every day at 23:00 UTC.

## 6. Deployment policies

A deployment policy decides **how the new version reaches your servers**.

| Policy | What happens | Downtime | If it fails |
|---|---|---|---|
| **All at once** | All instances updated together | Yes, short | Deploy the old version again |
| **Rolling** | One batch at a time. Less capacity during the deploy | No | Finished batches stay on the new version. Deploy the old version again |
| **Rolling with additional batch** | Adds extra instances first, so capacity stays full | No | Same as rolling |
| **Immutable** | Starts a full new set of instances, then removes the old set | No | New instances are deleted. Old ones were never touched |
| **Traffic splitting** | New set of instances gets a share of users first, such as 10% | No | Traffic goes back to the old instances |

Example with 4 instances and a batch size of 2:

```text
Rolling:                  4 running --> 2 serve while 2 update --> 4
Rolling + extra batch:    4 running --> 6 --> 4 always serve --> 4
Immutable:                4 old --> 4 old + 4 new --> 4 new
```

### Which one to pick

| Situation | Policy |
|---|---|
| Dev, where a short stop is fine | All at once (the fastest) |
| Test, or an app with spare capacity | Rolling |
| Production that needs full capacity | Rolling with additional batch |
| Production where a bad release is costly | Immutable |
| Trying the release on a few real users | Traffic splitting (a **canary** release) |

The table is common practice, not an AWS rule.

- **Traffic splitting needs an Application Load Balancer.**
- The default is **all at once**. The EB CLI uses **rolling** for load balanced environments. Check this before your first production deploy.
- During any policy except all at once, the old and new versions run together for a while. Your database changes must work with both.

Set it in a file inside your code, `.ebextensions/deploy.config`:

```yaml
option_settings:
  aws:elasticbeanstalk:command:
    DeploymentPolicy: RollingWithAdditionalBatch
    BatchSizeType: Percentage
    BatchSize: 25
```

## 7. Blue/green deployment

This is not one of the five policies. You run **two environments** and swap their URLs.

```text
1. Blue  = live environment, version 24
2. Clone it to make Green
3. Deploy version 25 to Green and test it
4. Swap environment URLs
5. Users now reach Green. Keep Blue for a while, to go back quickly
```

- The swap is a **DNS change**, so some users reach Blue until their DNS cache ends. Don't delete Blue straight away.
- The database must be **outside** both environments.
- You need blue/green for a big platform change, such as an incompatible platform version.

## 8. Settings and customization

| Tool | Use it for |
|---|---|
| **Environment properties** | Simple settings your code reads, such as `APP_ENV=production` |
| **Secrets Manager or Parameter Store** | Passwords and API keys. Beanstalk can load them as environment variables |
| **Procfile** | The command that starts your app |
| **`.ebextensions/*.config`** | Beanstalk settings and extra AWS resources |
| **`.platform/hooks/`** | Your own scripts during a deployment |

```text
shop/
  application.py
  requirements.txt
  Procfile
  .ebextensions/
    deploy.config
  .platform/
    hooks/
      prebuild/      runs before the app is set up
      predeploy/     runs after setup, before the app goes live
      postdeploy/    runs last, after the app is live
```

On Amazon Linux 2023, AWS recommends **Procfile and platform hooks** for running your own commands, instead of putting the commands in `.ebextensions`. `.ebextensions` is still the place for `option_settings`.

Loading a secret:

```yaml
option_settings:
  aws:elasticbeanstalk:application:environmentsecrets:
    DB_PASSWORD: arn:aws:secretsmanager:ap-south-1:111122223333:secret:shop-db-AbCd12
```

The EC2 instances need IAM permission to read the secret. If you change the secret later, restart the app servers, because running instances don't pick up the new value by themselves.

## 9. Database

Beanstalk can create an RDS database for you, but how you attach it matters.

| | Inside the environment | Outside the environment |
|---|---|---|
| Created by | Beanstalk | You, in RDS |
| Tied to the environment | Yes. Deleting the environment can delete the database | No |
| Several environments can use it | No | Yes |
| Use it for | Dev and test | **Production** |

If a database is already inside, set its deletion policy to **Retain** first. Then decouple it as a **separate** step. If you do both together, the old policy still applies, and you could lose the database.

## 10. Health and platform updates

| Color | Status | Meaning |
|---|---|---|
| Green | OK, Info | Working, or a normal operation is running |
| Yellow | Warning | Some requests are failing |
| Red | Degraded, Severe | Many requests are failing |
| Grey | Pending, Unknown, Suspended | Starting, or not enough data |

**Managed platform updates** install new platform versions in a weekly two-hour window that you choose. They use immutable updates, so the app stays up. They don't move you to a new major version or a new language version. You do that yourself, usually with blue/green.

> The Amazon Linux 2 platforms were retired in August 2026. Use **Amazon Linux 2023** for anything new.

## 11. Try it with the EB CLI

```bash
# Set up the project folder
eb init -p "Python 3.14 running on 64bit Amazon Linux 2023" shop --region ap-south-1

# Create a cheap practice environment, with one instance and no load balancer
eb create shop-dev --single

eb open              # open the site
eb deploy            # send a new version
eb status            # see the version and health
eb logs              # read the logs
eb swap              # blue/green URL swap

# Delete everything when you finish, so you stop paying
eb terminate --all
```

`eb terminate --all` deletes the application and **all** its environments. Use it only for practice.

## 12. Production example: a shopping app

`shop.awswithsandeep.com` is a Python app that runs in Mumbai.

| Need | Setup |
|---|---|
| Customers open the site | Route 53 alias record to the web environment |
| Survive one data center failing | Load balanced, at least 2 instances in 2 Availability Zones |
| A festival sale brings 5 times the traffic | Auto Scaling from 2 to 10 instances |
| Order emails and invoices | Worker environment with an SQS queue |
| Orders must never be lost | RDS Multi-AZ, created **outside** Beanstalk |
| Product images | S3 with CloudFront |
| Database password | Secrets Manager |
| Normal weekly release | Rolling with additional batch |
| New payment page | Traffic splitting, 10% for 15 minutes |
| New Python version | Blue/green |

**A release day:** Jenkins tests the code and deploys version 25 to `shop-test`. After approval, it deploys the same version to `shop-prod`. Beanstalk adds an extra batch, updates the rest in batches, and checks health after each one. If a batch is unhealthy, the deployment stops, and the team deploys version 24 again.

## 13. Cost

Beanstalk itself is **free**. You pay for what it creates:

- EC2 instances and their disks
- The load balancer, if there is one
- RDS, S3, CloudWatch logs and data transfer
- In Cluster mode, also an EKS cluster fee. AWS estimates about $72 per month in US East (N. Virginia)

Practice with `--single` and delete the environment afterwards. If you only stop the EC2 instance, Auto Scaling starts a new one. See the [pricing page](https://aws.amazon.com/elasticbeanstalk/pricing/).

## 14. When to choose something else

| You need | Use |
|---|---|
| A normal web app or API running quickly, with a small team | **Elastic Beanstalk** |
| Full control of the server | EC2 |
| Many containers, without Kubernetes | ECS, often with Fargate |
| Kubernetes, with full control of it | EKS |
| Many apps on Kubernetes, without managing it | Beanstalk **Cluster mode** |
| Small functions that run on events | Lambda |
| A static website | S3 with CloudFront |

**Beanstalk or CloudFormation?** Beanstalk is for running an **application**. CloudFormation is for creating **any AWS resources**. Beanstalk uses CloudFormation behind the scenes.

## 15. Common mistakes

| Mistake | Result |
|---|---|
| Production database inside the environment | Deleting the environment can delete the data |
| Leaving all at once on in production | Users see errors on every release |
| Saving uploads on the EC2 disk | Files are lost when the instance is replaced. Use S3 |
| Changing an instance by hand over SSH | The change is gone on the next new instance |
| Passwords written in the code | Anyone with the code can read them |
| Deleting Blue right after the swap | Users with old DNS answers get errors |
| Deleting an environment but keeping its DNS record | Someone else could take over that name |
| Changing the load balancer or Auto Scaling group directly | Beanstalk may overwrite it. Change it through Beanstalk |

## 16. Quick revision

- Beanstalk is **PaaS**: you bring code, and it builds and runs the servers.
- **Application** holds **versions**, and an **environment** runs one version.
- **Web tier** answers users. **Worker tier** reads from SQS.
- **All at once** is fastest, with downtime.
- **Rolling** has less capacity. **Additional batch** keeps full capacity.
- **Immutable** uses new instances, so rollback is safe.
- **Traffic splitting** is a canary, and needs an Application Load Balancer.
- **Blue/green** is two environments and a URL swap.
- Keep the production database **outside**.
- Beanstalk is free. You pay for the resources.
- **Cluster mode** runs on EKS. **Standard mode** runs on EC2.

## References

- [What is AWS Elastic Beanstalk?](https://docs.aws.amazon.com/elasticbeanstalk/latest/dg/Welcome.html)
- [Choosing a deployment policy](https://docs.aws.amazon.com/elasticbeanstalk/latest/dg/using-features.deploy-existing-version.html)
- [Deployment policies and settings](https://docs.aws.amazon.com/elasticbeanstalk/latest/dg/using-features.rolling-version-deploy.html)
- [Blue/green deployments](https://docs.aws.amazon.com/elasticbeanstalk/latest/dg/using-features.CNAMESwap.html)
- [Worker environments](https://docs.aws.amazon.com/elasticbeanstalk/latest/dg/using-features-managing-env-tiers.html)
- [Adding a database](https://docs.aws.amazon.com/elasticbeanstalk/latest/dg/using-features.managing.db.html)
- [Platform hooks](https://docs.aws.amazon.com/elasticbeanstalk/latest/dg/platforms-linux-extend.hooks.html)
- [Secrets as environment variables](https://docs.aws.amazon.com/elasticbeanstalk/latest/dg/AWSHowTo.secrets.env-vars.html)
- [Managed platform updates](https://docs.aws.amazon.com/elasticbeanstalk/latest/dg/environment-platform-update-managed.html)
- [Cluster mode announcement](https://aws.amazon.com/blogs/aws/aws-elastic-beanstalk-introduces-cluster-mode/)

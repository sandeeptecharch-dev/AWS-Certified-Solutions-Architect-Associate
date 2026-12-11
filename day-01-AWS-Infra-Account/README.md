# Day 1: Getting Started with AWS

> **City analogy:** AWS is a city you build. Today you get your **house** (an AWS account), lock the **master key** in a safe, and walk around the city to see its **cities (Regions)**, **neighbourhoods (AZs)** and **kiosks (Edge Locations)**.

**Theory notes:** [sections/01-getting-started.md](../../sections/01-getting-started.md)

## What you will be able to do by the end
- Explain Regions, Availability Zones, Local Zones, Wavelength Zones, Edge Locations and Outposts in one line each
- Show the difference between an **AZ Name** and an **AZ ID** using real commands
- Choose a Region using the 5 factors (**LDDPS**)
- Secure a new AWS account (root MFA + a budget alert)
- Name the main AWS service "districts"

## Practice files

| # | File | What you do | Time |
|---|---|---|---|
| 1 | [lab-01-account-setup.md](lab-01-account-setup.md) | Secure your account: root MFA, zero-spend budget, pick a Region | 20 min |
| 2 | [lab-02-explore-global-infra.md](lab-02-explore-global-infra.md) | Use AWS CLI in CloudShell to list Regions, AZs, Local and Wavelength Zones | 25 min |
| 3 | [scripts/list-regions.sh](scripts/list-regions.sh) | Print every Region with its friendly name and opt-in status | 5 min |
| 4 | [scripts/az-name-vs-id.sh](scripts/az-name-vs-id.sh) | Map AZ Names to AZ IDs in your account (compare with a friend!) | 5 min |
| 5 | [scripts/region_latency.py](scripts/region_latency.py) | Measure which Regions are fastest from where you sit | 5 min |
| 6 | [quiz.md](quiz.md) | 12 exam-style questions with answers | 15 min |

**Cost:** everything here is free. The labs only *read* information; nothing is launched.

## What you need
- An AWS account (Lab 1 walks through securing it)
- A browser. We use **AWS CloudShell**, which already has the AWS CLI and Python installed and logged in.
- Optional: AWS CLI v2 and Python 3 on your own laptop

## Save your work with Git

```bash
# first time only
git clone <your-repo-url> aws-saa-study-notes
cd aws-saa-study-notes

# after finishing today's practice
git add days/day-01-getting-started sections/01-getting-started.md
git commit -m "Day 1: Getting Started with AWS - labs, scripts, quiz"
git push
```

Tip: paste your own command outputs into a `my-output.md` file in this folder so you can compare later.

## Day 1 checklist
- [ ] Root user has MFA turned on
- [ ] Zero-spend (or $5) budget created
- [ ] Ran `list-regions.sh` and found my nearest Region
- [ ] Ran `az-name-vs-id.sh` and noted my AZ ID mapping
- [ ] Ran `region_latency.py` and confirmed my fastest Region
- [ ] Scored 10/12 or more on the quiz

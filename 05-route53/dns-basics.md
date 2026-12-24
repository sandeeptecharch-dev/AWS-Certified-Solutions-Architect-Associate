# DNS Basics

DNS (Domain Name System) is the phone book of the internet. People remember names like `www.example.com`, computers connect to IP addresses like `11.22.33.44`, and DNS turns one into the other.

Related notes: [route-53-routing-policies.md](route-53-routing-policies.md)

## Contents

- [1. What DNS does](#1-what-dns-does)
- [2. Parts of a name](#2-parts-of-a-name)
- [3. Who does what](#3-who-does-what)
- [4. How DNS resolution works](#4-how-dns-resolution-works)
- [5. TTL and caching](#5-ttl-and-caching)
- [6. Zone file and record types](#6-zone-file-and-record-types)
- [7. Production example: moving a website to a new server](#7-production-example-moving-a-website-to-a-new-server)
- [8. Common problems](#8-common-problems)
- [9. Corrections to the slides](#9-corrections-to-the-slides)
- [10. Quick revision](#10-quick-revision)
- [References](#references)

## 1. What DNS does

```text
Laptop  -- "www.example.com?" -->  DNS server
Laptop  <-- "11.22.33.44" -------  DNS server
Laptop  -- opens the website --->  11.22.33.44
```

DNS only gives the address. The website traffic then goes straight from the laptop to the server, not through DNS.

## 2. Parts of a name

Example: `https://webserver.awswithsandeep.com.`

| Part | In the example | Meaning |
|---|---|---|
| Protocol | `https://` | How to connect. It is not part of the DNS name |
| Subdomain | `webserver` | A name you create under your domain |
| **SLD** (Second Level Domain) | `awswithsandeep` | The part you choose when you buy the domain |
| **TLD** (Top Level Domain) | `com` | The last part, such as `.com`, `.us` or `.gov` |
| Root | the last `.` | The top of DNS. It is usually hidden |
| **Zone apex** | `awswithsandeep.com` | The main domain, with nothing in front |
| **FQDN** (Fully Qualified Domain Name) | `webserver.awswithsandeep.com.` | The complete name, from the host up to the root |

## 3. Who does what

| Term | Simple meaning | Example |
|---|---|---|
| **Domain registrar** | The shop where you buy the domain | Route 53, GoDaddy, Namecheap |
| **Domain registry** | The company that runs a TLD | Verisign for `.com` |
| **DNS resolver** (local DNS server) | The helper that finds the answer for you | Run by your ISP or company |
| **Name server** | The server that holds your records and answers questions about them | Route 53 name servers |
| **Zone file** | The list of DNS records for a domain | Route 53 calls the container a **hosted zone** |

The registrar and the DNS service can be different companies. You can buy a domain at GoDaddy and keep its records in Route 53. To do that, enter the four Route 53 name servers in your GoDaddy settings.

## 4. How DNS resolution works

You open `example.com` for the first time:

| Step | What happens |
|---|---|
| 1 | Your laptop asks the local DNS server for `example.com` |
| 2, 3 | The local server asks a **root** server, which replies "ask the `.com` servers" |
| 4, 5 | It asks a **.com** server, which replies "ask the `example.com` name servers" |
| 6, 7 | It asks the **example.com** name server, which replies "11.22.33.44" |
| 8 | The local server gives the IP to your laptop, and both keep a copy |
| 9 | Your browser connects to 11.22.33.44 over HTTP or HTTPS |

It is like finding someone in a big company. Reception sends you to the building, the building sends you to the team, and the team gives you the desk number.

The next visit is faster, because the answer comes from the cache and steps 2 to 7 are skipped.

## 5. TTL and caching

**TTL** (Time To Live) is how many seconds an answer may be kept in the cache.

| TTL | Good | Bad |
|---|---|---|
| Long, such as 172800 (two days) | Fewer DNS queries, lower Route 53 bill | Changes take longer to reach users |
| Short, such as 60 | Changes reach users quickly | More queries, higher bill |

## 6. Zone file and record types

```text
example.com.   IN  SOA  ns1.example.com. admin.example.com. ...
example.com.   IN  NS   ns1.example.com.
example.com.   IN  NS   ns2.example.com.
www            IN  A    192.0.2.10
example.com.   IN  MX   10 mail.example.com.
mail           IN  A    192.0.2.20
```

| Record | What it holds | Example use |
|---|---|---|
| **A** | IPv4 address | `www` points to 192.0.2.10 |
| **AAAA** | IPv6 address | The same, for IPv6 |
| **CNAME** | Another name | `shop` points to `myshop.example.net` |
| **MX** | Mail server and its priority. The lowest number is tried first | Email for `@example.com` |
| **NS** | The name servers for the domain | Set when the zone is created |
| **SOA** | Basic information about the zone | Set when the zone is created |
| **TXT** | Text | Proving you own the domain, email security (SPF) |

> **CNAME doesn't work at the zone apex.** `www.example.com` can be a CNAME, but `example.com` can't. In Route 53, use an **alias record** there. It can point to a load balancer, CloudFront or an S3 website, and alias queries to AWS resources are free.

## 7. Production example: moving a website to a new server

The website runs on 192.0.2.10 and must move to 192.0.2.50. The TTL is 86400 seconds (one day).

1. **A day or more before:** lower the TTL to 60 seconds, then wait a full day so the old copies expire.
2. **Moving day:** change the A record to 192.0.2.50.
3. **Check:** run `dig www.example.com` and confirm the new IP.
4. **Keep the old server running** until its traffic stops.
5. **Afterwards:** raise the TTL again.

Without step 1, some users could keep reaching the old server for a whole day.

## 8. Common problems

| Problem | What to check |
|---|---|
| Changed a record but still see the old site | The old answer is cached until the TTL ends |
| New domain doesn't open | The registrar must list the same name servers as your hosted zone |
| Can't create a CNAME for `example.com` | Not allowed at the zone apex. Use an alias record |
| Works for a colleague but not for you | You use different DNS servers with different cached answers |

Useful commands:

```bash
dig www.example.com          # the answer and the TTL left
dig NS example.com           # the name servers
dig +trace www.example.com   # every step from the root
nslookup www.example.com     # also works on Windows
```

## 9. Corrections to the slides

| Slide says | More exact |
|---|---|
| "Subdomain or Second Level Domains (SLD)", with `api.amazon.com` as the example | They are different. `amazon` is the SLD and `api` is the subdomain. The diagram on the same slide is right |
| `.com` server is managed by IANA | Verisign runs `.com`. IANA manages the root zone, which is the list of TLDs |
| Root server is managed by ICANN | There are 13 root server names run by 12 organisations. ICANN is one of them |
| Name server is managed by the domain registrar | It is managed by your **DNS service**, which may or may not be your registrar |
| `mail IN MX 10 mail.example.com.` | This handles email for `@mail.example.com`. For `@example.com`, the MX record goes on `example.com`, as in section 6 |

## 10. Quick revision

- **DNS** turns a name into an IP address.
- The order is **local DNS server, root, .com, name server**.
- **Registrar** sells the domain, and the **name server** answers for it.
- **Zone apex** is `example.com`, and a **subdomain** is `www.example.com`.
- **TTL** is how long an answer is cached. Lower it before a change.
- No **CNAME** at the zone apex. Use an **alias** in Route 53.

## References

- [Route 53 concepts](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/route-53-concepts.html)
- [Supported DNS record types](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/ResourceRecordTypes.html)
- [Alias and non-alias records](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resource-record-sets-choosing-alias-non-alias.html)
- [IANA: .com](https://www.iana.org/domains/root/db/com.html) and [root servers](https://www.iana.org/domains/root/servers)

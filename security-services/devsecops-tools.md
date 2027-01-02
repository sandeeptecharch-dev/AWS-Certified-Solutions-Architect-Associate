# DevSecOps Tools

**DevSecOps** means checking security at every step of DevOps, automatically, instead of once at the end. This note explains the kinds of tools, the popular names in each kind, and where each one goes in a pipeline.

Related notes: [s3-security.md](s3-security.md), [iam-access-analyzer-for-s3.md](iam-access-analyzer-for-s3.md), [amazon-macie.md](amazon-macie.md), [cloudwatch-logs.md](cloudwatch-logs.md)

Checked against the tools' own documentation in January 2027. There was no course slide for this topic. New tools appear all the time, so this covers the widely used ones, not every tool that exists.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. Where each tool goes](#2-where-each-tool-goes)
- [3. All tools in one table](#3-all-tools-in-one-table)
- [4. Secret scanning: Gitleaks](#4-secret-scanning-gitleaks)
- [5. SAST: SonarQube and Semgrep](#5-sast-sonarqube-and-semgrep)
- [6. SCA: npm audit and Dependency-Check](#6-sca-npm-audit-and-dependency-check)
- [7. IaC scanning: Checkov](#7-iac-scanning-checkov)
- [8. Container scanning: Trivy](#8-container-scanning-trivy)
- [9. SBOM and signing: Syft and Cosign](#9-sbom-and-signing-syft-and-cosign)
- [10. DAST: ZAP](#10-dast-zap)
- [11. Kubernetes: kube-bench and Kyverno](#11-kubernetes-kube-bench-and-kyverno)
- [12. Runtime security: Falco](#12-runtime-security-falco)
- [13. Storing secrets: Vault and cloud services](#13-storing-secrets-vault-and-cloud-services)
- [14. Cloud security: Prowler and AWS services](#14-cloud-security-prowler-and-aws-services)
- [15. A Jenkins pipeline with these tools](#15-a-jenkins-pipeline-with-these-tools)
- [16. Which tools should I start with?](#16-which-tools-should-i-start-with)
- [17. Production examples](#17-production-examples)
- [18. Common problems](#18-common-problems)
- [19. Old tools to avoid](#19-old-tools-to-avoid)
- [20. Quick revision](#20-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of an airport. Security isn't one guard at the aeroplane door. There are checks at many points, and each looks for something different.

| Airport | DevSecOps |
|---|---|
| Check your bag at home | **Secret scanning** before you commit |
| Passport check | **SAST**: checks the code you wrote |
| Check what other people gave you to carry | **SCA**: checks the libraries you use |
| X-ray of the packed bag | **Container scanning** |
| Seal on the bag after the check | **Image signing** |
| Guard at the gate | **Kubernetes policy**: refuses unsafe pods |
| Cameras during the trip | **Runtime security** |

**Shift left** means finding problems early. A bug found on a laptop takes minutes to fix. The same bug found in production can mean an incident.

### Four terms to know

| Term | Full name | Checks | App must be running? |
|---|---|---|---|
| **SAST** | Static Application Security Testing | Your own source code | No |
| **SCA** | Software Composition Analysis | Libraries you installed | No |
| **DAST** | Dynamic Application Security Testing | The live app, from outside, like an attacker | **Yes** |
| **IaC scanning** | Infrastructure as Code scanning | Terraform, Kubernetes YAML, Dockerfiles | No |

A **CVE** is a public ID for a known security problem, such as `CVE-2021-44228` (Log4Shell). **CVSS** is its severity score, from 0 to 10.

## 2. Where each tool goes

```text
Plan ─> Code ─> Build ─> Package ─> Test ─> Deploy ─> Run
 │       │       │         │         │        │        │
 │       │       │         │         │        │        └ Falco, Prowler, GuardDuty
 │       │       │         │         │        └ Kyverno, kube-bench
 │       │       │         │         └ ZAP (DAST)
 │       │       │         └ Trivy, Syft, Cosign
 │       │       └ SonarQube, Semgrep, npm audit, Checkov
 │       └ Gitleaks, editor plugins
 └ Threat modelling (OWASP Threat Dragon)
```

Secrets storage (Vault, AWS Secrets Manager, Azure Key Vault) is used by every step.

## 3. All tools in one table

"Free" means there is an open source or free version. Many of these also have a paid edition.

| Kind | Free | Paid or cloud service |
|---|---|---|
| **Threat modelling** | OWASP Threat Dragon, Microsoft Threat Modeling Tool | IriusRisk |
| **Secret scanning** | **Gitleaks**, Betterleaks, TruffleHog, detect-secrets | GitGuardian, GitHub Secret Protection |
| **SAST** | **SonarQube Community Build**, **Semgrep**, Opengrep, Bandit (Python), gosec (Go) | SonarQube Server, Checkmarx, Veracode, OpenText Fortify, GitHub CodeQL (free for public repositories) |
| **SCA** | **npm audit**, **OWASP Dependency-Check**, OWASP Dependency-Track, OSV-Scanner, Dependabot, Renovate | Snyk (has a free plan), Mend, Black Duck |
| **IaC scanning** | **Checkov**, **Trivy**, KICS, Conftest (OPA) | Snyk IaC, Prisma Cloud / Cortex Cloud |
| **Dockerfile check** | Hadolint | |
| **Container scanning** | **Trivy**, Grype, Clair | Amazon Inspector, Microsoft Defender for Containers, Docker Scout, Snyk Container |
| **SBOM** | **Syft**, Trivy | |
| **Signing** | **Cosign** (Sigstore), Notation | AWS Signer |
| **DAST** | **ZAP**, Nuclei | Burp Suite, Invicti |
| **Kubernetes checks** | **kube-bench**, Kubescape, Polaris | |
| **Kubernetes policy** | **Kyverno**, OPA Gatekeeper | |
| **Runtime security** | **Falco**, Tetragon, Tracee | Sysdig, Aqua, GuardDuty Runtime Monitoring |
| **Secrets storage** | **HashiCorp Vault**, OpenBao, SOPS, Sealed Secrets, External Secrets Operator | AWS Secrets Manager, Azure Key Vault |
| **Cloud security** | **Prowler**, ScoutSuite | AWS Security Hub, Microsoft Defender for Cloud, Wiz |
| **Threat detection and logs** | Wazuh | GuardDuty, Splunk, Microsoft Sentinel |
| **All results in one place** | OWASP DefectDojo | |

You don't need them all. Pick **one tool for each kind**. The next sections explain the ones in **bold**.

## 4. Secret scanning: Gitleaks

**Finds:** passwords, API keys and tokens in Git, including **old commits**.

**Why:** deleting a password in a new commit doesn't remove it. It stays in the Git history, where anyone with the repository can read it.

```bash
# The whole Git history. --redact hides the secret in the output
gitleaks git . --redact -v

# Only the files in a folder, without Git history
gitleaks dir . --redact
```

Exit code `1` means a secret was found, so the pipeline stops.

Stop secrets **before the commit** with [pre-commit](https://pre-commit.com). Put this in `.pre-commit-config.yaml`, then run `pre-commit install`:

```yaml
repos:
  - repo: https://github.com/gitleaks/gitleaks
    rev: v8.30.1
    hooks:
      - id: gitleaks
```

> **If a secret was pushed, change it at once.** Create a new key and disable the old one. Cleaning the Git history comes second, because someone may have copied it already.

**Good to know:** Gitleaks now gets security fixes only. Its creator moved to **Betterleaks**, which is made to accept Gitleaks options and config files. Gitleaks still works. For a new project, look at both.

## 5. SAST: SonarQube and Semgrep

**Finds:** unsafe code that you wrote, such as SQL injection, weak encryption, or user input run as code.

```javascript
// Bad: the user can change the SQL query
db.query("SELECT * FROM orders WHERE id = " + req.params.id);

// Good: the value is sent separately
db.query("SELECT * FROM orders WHERE id = ?", [req.params.id]);
```

| | **SonarQube** | **Semgrep** |
|---|---|---|
| Runs as | A server with a web dashboard | A command |
| Checks | Bugs, code quality, test coverage **and** security | Mainly security |
| Your own rules | Harder | **Easy**: a short YAML file |
| Good for | A team that wants history and reports | Fast checks in a pipeline |

### SonarQube

```bash
docker run --rm \
  -e SONAR_HOST_URL="https://sonar.example.com" \
  -e SONAR_TOKEN="$SONAR_TOKEN" \
  -v "$PWD:/usr/src" \
  sonarsource/sonar-scanner-cli \
  -Dsonar.projectKey=order-service \
  -Dsonar.qualitygate.wait=true
```

A **quality gate** is a pass or fail rule, such as "no new serious issues". `sonar.qualitygate.wait=true` makes the command fail when the gate fails. Without it, the pipeline stays green.

### Semgrep

```bash
# Ready-made rules, downloaded from Semgrep
semgrep scan --config auto --error
```

`--error` gives exit code `1` when something is found. Your own rule, saved as `no-eval.yaml`:

```yaml
rules:
  - id: no-eval
    languages: [javascript]
    severity: ERROR
    message: Do not run user input as code
    pattern: eval(...)
```

```bash
semgrep scan --config no-eval.yaml --error --metrics=off
```

**Opengrep** is a free copy (fork) of Semgrep by a group of other companies. It comes without rules, so you bring your own.

## 6. SCA: npm audit and Dependency-Check

**Finds:** known CVEs in the libraries you use. Most of the code in a modern app comes from other people, so this matters as much as SAST.

```bash
# Node.js: built in, nothing to install
npm audit --audit-level=high
```

It fails only for **high** and **critical** problems. `npm audit fix` installs safe updates.

**OWASP Dependency-Check** is popular for **Java** and .NET:

```bash
dependency-check.sh --project order-service --scan . \
  --format HTML --out reports \
  --failOnCVSS 7 --nvdApiKey "$NVD_API_KEY"
```

- Get a free **NVD API key**. Without it, downloading the CVE list is much slower.
- Since **April 2026**, the US vulnerability database (NVD) adds full details only to the most important CVEs. Tools that depend only on NVD can miss some, so use a second source too, such as Trivy or OSV-Scanner.

**Dependabot** and **Renovate** do the next step: they open a pull request with the newer version.

## 7. IaC scanning: Checkov

**Finds:** unsafe settings in Terraform, CloudFormation, Kubernetes YAML, Helm and Dockerfiles, **before** anything is created.

```hcl
resource "aws_security_group" "web" {
  name = "web"
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]   # Bad: SSH open to the whole internet
  }
}
```

```bash
pip install checkov
checkov -d . --compact --quiet
```

`--quiet` shows only the failed checks. Checkov fails this file.

Sometimes a finding is fine for you. Skip that one check **with a reason**, inside the resource:

```hcl
resource "aws_s3_bucket" "website" {
  #checkov:skip=CKV_AWS_20:This bucket is a public website
  bucket = "awswithsandeep"
}
```

Trivy can do this job too: `trivy config .`

## 8. Container scanning: Trivy

**Finds:** known CVEs in an image, both in the operating system packages and in your app's libraries. Trivy also scans files, IaC, secrets and whole clusters, so it is a good first tool.

```bash
# Show serious problems
trivy image --severity HIGH,CRITICAL order-service:1.4.2

# In a pipeline: fail, but only when a fix exists
trivy image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 order-service:1.4.2

# Other targets
trivy fs .                     # a project folder
trivy config .                 # Terraform, Kubernetes, Dockerfile
trivy k8s --report summary     # a whole cluster
```

> Trivy returns exit code `0` even when it finds problems. Add `--exit-code 1` or your pipeline will never fail.

**The easiest fix is a smaller image.** Fewer packages means fewer CVEs:

```dockerfile
FROM node:24-alpine
WORKDIR /app
COPY package*.json ./
RUN npm ci --omit=dev
COPY . .
USER node
CMD ["node", "app.js"]
```

`USER node` stops the app from running as root.

### A lesson from March 2026

Attackers took over Trivy's release process and published bad versions that **stole secrets from pipelines**. Trivy `0.69.4` to `0.69.6` and almost all older tags of its GitHub Action were affected for some hours. Newer versions are safe, but the lesson is for every tool:

- **Don't use `latest`** in a pipeline. Use an exact version.
- Pin GitHub Actions to the **full commit SHA**, and images to the **digest** (`@sha256:...`). A tag can be moved to different code, but a SHA can't.
- Give the scan step **only the secrets it needs**. A scanner doesn't need your production password.

## 9. SBOM and signing: Syft and Cosign

An **SBOM** (Software Bill of Materials) is the ingredient list of your app: every package and its version.

**Why:** when the next Log4Shell appears, you search your SBOMs and know in minutes which services are affected.

```bash
syft order-service:1.4.2 -o cyclonedx-json=sbom.json

# Later, check the same list for new CVEs, without the image
grype sbom:./sbom.json
```

**Cosign** signs an image, so you can prove that **your pipeline** built it and nobody changed it.

```bash
cosign generate-key-pair                       # once: cosign.key and cosign.pub

# Sign the digest, not the tag
cosign sign --yes --key cosign.key myregistry.azurecr.io/order-service@sha256:<digest>

cosign verify --key cosign.pub myregistry.azurecr.io/order-service@sha256:<digest>
```

Keep `cosign.key` in a secrets store, never in Git.

GitHub Actions and GitLab can sign **without a key** (keyless): Cosign uses the pipeline's own identity.

> By default, Cosign writes the signing details to a **public** log, with or without a key. Check that your company accepts this.

## 10. DAST: ZAP

**Finds:** problems you can see only in a running app, such as missing security headers and unsafe cookies. ZAP used to be called **OWASP ZAP**.

```bash
docker run --rm -v "$PWD:/zap/wrk/:rw" -t ghcr.io/zaproxy/zaproxy:stable \
  zap-baseline.py -t https://staging.example.com -r zap-report.html
```

| Scan | What it does | Where |
|---|---|---|
| **Baseline** (`zap-baseline.py`) | Opens pages for about a minute and only **looks** | Every deployment to staging |
| **Full** (`zap-full-scan.py`) | Sends **real attacks**, and can take hours | A test environment only, for example weekly |

Exit codes: `0` passed, `1` at least one FAIL, `2` only warnings, `3` another error. Every problem is a **warning** at first. Use a config file (`-c`) to turn the important ones into FAIL.

> Scan only apps that you own or have written permission to test. A full scan can change or delete data.

## 11. Kubernetes: kube-bench and Kyverno

| | **kube-bench** | **Kyverno** |
|---|---|---|
| Question | Is the **cluster** set up safely? | Is this **pod** allowed in? |
| How | Compares nodes with the CIS Benchmark, a public security checklist | Checks each request to the cluster |
| Stops anything? | No, it only reports | **Yes** |

### kube-bench

Download `job.yaml` from the [kube-bench repository](https://github.com/aquasecurity/kube-bench), then:

```bash
kubectl apply -f job.yaml
kubectl logs job/kube-bench
```

On **EKS, AKS and GKE** it can check only the worker nodes, because the cloud provider runs the control plane. EKS has its own file, `job-eks.yaml`.

### Kyverno

This policy allows only images from your own registry. Save it as `only-our-registry.yaml`:

```yaml
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: only-our-registry
spec:
  validationActions: [Audit]
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods"]
  validations:
    - expression: >-
        (object.spec.containers + object.spec.?initContainers.orValue([]))
        .all(c, c.image.startsWith('myregistry.azurecr.io/'))
      message: Use images from myregistry.azurecr.io only.
```

1. Start with `Audit`. It only reports, so nothing breaks.
2. Read the results with `kubectl get policyreport -A`, and fix what fails. Tools such as Falco come from other registries, so copy their images to yours or exclude their namespaces.
3. Change `Audit` to `Deny`.

> **Old tutorials use `kind: ClusterPolicy`.** Kyverno **1.20** no longer enforces it. If you upgrade with old policies, they stop protecting the cluster. Move them to the new kinds first.

**OPA Gatekeeper** does the same job with rules written in the Rego language.

## 12. Runtime security: Falco

**Finds:** strange behaviour in a running container, such as someone opening a shell or reading a password file. Scanners look for **known** problems before deployment. Falco sees what happens **after** it.

```bash
helm repo add falcosecurity https://falcosecurity.github.io/charts
helm repo update
helm install falco falcosecurity/falco --create-namespace --namespace falco
```

Try it with a ready-made rule:

```bash
kubectl exec -it <pod> -- sh
# In another terminal
kubectl logs -n falco -l app.kubernetes.io/name=falco -c falco | grep "shell"
```

Falco reports the shell, but **doesn't stop it**. Send its alerts to Slack, email or your log system, or nobody will see them.

## 13. Storing secrets: Vault and cloud services

Scanning finds leaked secrets. These tools give secrets a safe home, so they don't leak.

| Tool | Choose it when |
|---|---|
| **AWS Secrets Manager** | You are on AWS. It can change passwords automatically |
| **Azure Key Vault** | You are on Azure, for example with AKS |
| **HashiCorp Vault** | You use many clouds, or want passwords that expire by themselves |
| **OpenBao** | You want an open source fork of Vault. Vault itself changed to the Business Source License in 2023 |
| **External Secrets Operator** | You want to copy secrets from any of these into Kubernetes |
| **SOPS**, **Sealed Secrets** | You want to keep **encrypted** secrets in Git |

> A normal Kubernetes Secret is only **base64 encoded**, which anyone can reverse. Don't commit it to Git.

## 14. Cloud security: Prowler and AWS services

**Prowler** checks your AWS, Azure, Google Cloud or Kubernetes setup against hundreds of rules:

```bash
pip install prowler
prowler aws --severity critical high
```

It needs read-only access.

| AWS service | What it does |
|---|---|
| **GuardDuty** | Finds attacks happening now, such as a stolen key used from a strange place |
| **Inspector** | Finds CVEs in EC2, ECR images and Lambda |
| **Macie** | Finds personal data in S3 |
| **AWS Config** | Records each change and checks it against rules |
| **Security Hub** | Shows the results of the others in one place |
| **WAF** | Blocks bad web requests |

On Azure, **Microsoft Defender for Cloud** covers much of this.

## 15. A Jenkins pipeline with these tools

An example for a Node.js service that goes to Azure Container Registry. Gitleaks, Semgrep, Checkov, Trivy, Syft and Cosign must be installed on the Jenkins agent, and the agent must be logged in to the registry.

```groovy
pipeline {
  agent any
  environment {
    IMAGE = "myregistry.azurecr.io/order-service:${env.BUILD_NUMBER}"
  }
  stages {
    stage('Secrets') {
      steps { sh 'gitleaks git . --redact' }
    }
    stage('Code, libraries and IaC') {
      parallel {
        stage('SAST') { steps { sh 'semgrep scan --config auto --error' } }
        stage('SCA')  { steps { sh 'npm audit --audit-level=high' } }
        stage('IaC')  { steps { sh 'checkov -d . --compact --quiet' } }
      }
    }
    stage('Build') {
      steps { sh 'docker build -t "$IMAGE" .' }
    }
    stage('Scan image') {
      steps {
        sh 'trivy image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 "$IMAGE"'
        sh 'syft "$IMAGE" -o cyclonedx-json=sbom.json'
      }
    }
    stage('Push and sign') {
      steps {
        withCredentials([
          file(credentialsId: 'cosign-key', variable: 'COSIGN_KEY'),
          string(credentialsId: 'cosign-password', variable: 'COSIGN_PASSWORD')
        ]) {
          sh '''
            docker push "$IMAGE"
            DIGEST=$(docker inspect --format '{{index .RepoDigests 0}}' "$IMAGE")
            cosign sign --yes --key "$COSIGN_KEY" "$DIGEST"
          '''
        }
      }
    }
    stage('Deploy to staging') {
      steps { sh './deploy-staging.sh "$IMAGE"' }
    }
    stage('DAST') {
      steps {
        sh '''
          docker run --rm -v "$PWD:/zap/wrk/:rw" -t ghcr.io/zaproxy/zaproxy:stable \
            zap-baseline.py -t https://staging.example.com -r zap-report.html -I
        '''
      }
    }
  }
  post {
    always {
      archiveArtifacts artifacts: 'sbom.json, zap-report.html', allowEmptyArchive: true
    }
  }
}
```

- The image is scanned **before** the push, so a bad image never reaches the registry.
- `-I` stops ZAP warnings from failing the build. Remove it when the warnings are fixed.
- The commands are in single quotes, so Jenkins doesn't put secrets into the script text.
- `deploy-staging.sh` stands for your own deployment script.
- For real use, replace `:stable` with an exact version.

## 16. Which tools should I start with?

Adding ten tools on one day gives you thousands of findings, and people start to ignore them. Go step by step:

| Step | Add | Why first |
|---|---|---|
| 1 | **Gitleaks** | Quick to set up, and a leaked key is urgent |
| 2 | **Trivy** for images and IaC | One tool, many checks |
| 3 | **npm audit** or Dependabot | Nothing to install |
| 4 | **Semgrep** or **SonarQube** | Needs time to adjust the rules |
| 5 | **ZAP** baseline on staging | Needs a running environment |
| 6 | **Kyverno**, then **Falco** | Needs Kubernetes experience |

For each tool: first **only report**, then fail on **critical**, then also fail on **high**.

## 17. Production examples

| Situation | Tool | What happens |
|---|---|---|
| A developer of a food delivery app commits a payment gateway key | Gitleaks | The commit is blocked on the laptop |
| A new CVE appears in a library used by some of 16 microservices | Syft + Grype | The team searches the SBOMs and updates only the affected services |
| Terraform opens a database to the internet | Checkov | The pull request fails, so the database is never exposed |
| The base image is a year old | Trivy | The build fails. The team updates the base image |
| Someone runs an unknown image from Docker Hub in production | Kyverno | The cluster refuses the pod |
| An attacker opens a shell in the order service pod | Falco | The on-call engineer gets an alert |
| An access key is used from another country at night | GuardDuty | The team disables the key |

## 18. Common problems

| Problem | What to do |
|---|---|
| The scan finds problems but the pipeline is green | Add `--exit-code 1` (Trivy), `--error` (Semgrep) or `sonar.qualitygate.wait=true` (SonarQube) |
| Too many findings | Start with critical only. Use `--ignore-unfixed` |
| A finding is wrong (**false positive**) | Skip that one check, with a reason. Don't turn off the tool |
| The build became slow | Run scans in parallel. Move full ZAP scans to night |
| Gitleaks finds nothing in CI | The pipeline may download only the last commit. Get the full history (`fetch-depth: 0` in GitHub Actions) |
| Yesterday's image passed, today it fails | Normal: a new CVE was published. Scan images in the registry again every day |
| A CVE has no fix | Check if you really use that part, write down the decision, and look again later |

## 19. Old tools to avoid

Many tutorials still use these:

| Old tool | Status | Use instead |
|---|---|---|
| **tfsec** | Became part of Trivy | `trivy config` |
| **Terrascan** | Archived in November 2025 | Checkov or Trivy |
| **kube-hunter** | No longer developed | Trivy (`trivy k8s`) |
| **Kyverno `ClusterPolicy`** | Not enforced from 1.20 | `ValidatingPolicy` and the other new kinds |
| `gitleaks detect`, `gitleaks protect` | Deprecated commands | `gitleaks git`, `gitleaks dir` |

## 20. Quick revision

- **DevSecOps** = automatic security checks at every step. **Shift left** = find problems early.
- **SAST** = your code. **SCA** = other people's libraries. **DAST** = the running app.
- **Gitleaks** secrets, **SonarQube/Semgrep** code, **Checkov** IaC, **Trivy** images, **ZAP** live app.
- **Syft** makes the ingredient list, **Cosign** signs the image.
- **Kyverno** stops unsafe pods, **kube-bench** checks the cluster, **Falco** watches at runtime.
- **Vault, Secrets Manager and Key Vault** store secrets. A Kubernetes Secret is only base64.
- A leaked secret must be **changed**, not only deleted.
- Pin tool versions. A security tool can be attacked too.
- No tool finds everything. Code reviews and good access control still matter.

The **OWASP Top 10** is the best-known list of web app risks. In the 2025 edition, number 1 is **Broken Access Control**, which scanners often miss, and number 3 is **Software Supply Chain Failures**, which sections 6, 8 and 9 help with.

## References

- [OWASP Top 10: 2025](https://top10.owasp.org/2025/0x00_2025-Introduction/)
- [Gitleaks](https://github.com/gitleaks/gitleaks) and [Betterleaks](https://github.com/betterleaks/betterleaks)
- [SonarScanner CLI](https://docs.sonarsource.com/sonarqube-server/2026.3/analyzing-source-code/scanners/sonarscanner) and [failing a pipeline on the quality gate](https://docs.sonarsource.com/sonarqube-server/2026.6/analyzing-source-code/ci-integration/not-integrated-tools)
- [Semgrep and Opengrep compared](https://docs.semgrep.dev/faq/comparisons/opengrep) (written by Semgrep)
- [Dependency-Check options](https://dependency-check.github.io/DependencyCheck/dependency-check-cli/arguments.html) and [NVD changes, April 2026](https://www.nist.gov/news-events/news/2026/04/nist-updates-nvd-operations-address-record-cve-growth)
- [Checkov](https://github.com/bridgecrewio/checkov)
- [Trivy](https://github.com/aquasecurity/trivy) and the [March 2026 security advisory](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23)
- [Syft](https://github.com/anchore/syft), [Grype](https://github.com/anchore/grype) and [Cosign](https://docs.sigstore.dev/quickstart/quickstart-cosign/)
- [ZAP baseline scan](https://www.zaproxy.org/docs/docker/baseline-scan/) and [full scan](https://www.zaproxy.org/docs/docker/full-scan/)
- [kube-bench](https://github.com/aquasecurity/kube-bench) and [how to run it](https://github.com/aquasecurity/kube-bench/blob/main/docs/running.md)
- [Kyverno: moving to the new policies](https://kyverno.io/docs/guides/migration-to-cel/)
- [Falco Helm chart](https://github.com/falcosecurity/charts/blob/master/charts/falco/README.md)
- [Terrascan](https://github.com/tenable/terrascan) (archived) and [kube-hunter](https://github.com/aquasecurity/kube-hunter) (no longer developed)

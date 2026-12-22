# S3 Lifecycle

S3 Lifecycle is a set of rules that automatically moves old files to cheaper storage or deletes them. You decide the number of days, and S3 does the work.

Related notes: [s3-storage-classes.md](s3-storage-classes.md), [s3-versioning-and-object-lock.md](s3-versioning-and-object-lock.md)

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. The two actions](#2-the-two-actions)
- [3. The waterfall](#3-the-waterfall)
- [4. Which files does a rule apply to?](#4-which-files-does-a-rule-apply-to)
- [5. Rules to remember](#5-rules-to-remember)
- [6. Lifecycle or Intelligent-Tiering?](#6-lifecycle-or-intelligent-tiering)
- [7. Production example: application logs](#7-production-example-application-logs)
- [8. Common mistakes](#8-common-mistakes)
- [9. Quick revision](#9-quick-revision)

## 1. The idea in simple words

Think of clothes at home.

| Clothes | S3 |
|---|---|
| New clothes stay in the wardrobe | **Standard** |
| After a season, they go to the top shelf | **Standard-IA** |
| Later, they go to the storeroom | **Glacier** |
| After some years, you give them away | **Expire (delete)** |

## 2. The two actions

| Action | What it does | Example |
|---|---|---|
| **Transition** | Moves objects to a cheaper class | Standard to Standard-IA after 30 days |
| **Expiration** | Deletes objects or old versions | Delete logs after 1 year |

A rule can also clean up **unfinished multipart uploads**. These are parts of large files whose upload never completed. You pay for them, but they don't appear in the normal file list.

## 3. The waterfall

Water only flows down. Lifecycle moves objects to colder classes, never back up.

```text
Standard
  └─> Standard-IA
        └─> Intelligent-Tiering
              └─> One Zone-IA
                    └─> Glacier Instant Retrieval
                          └─> Glacier Flexible Retrieval
                                └─> Glacier Deep Archive

Any class can also go straight to: Expire (delete)
```

- You can skip steps, such as Standard straight to Deep Archive.
- To bring an object back to Standard, you must copy it yourself. Objects in Glacier Flexible Retrieval or Deep Archive must be restored first.

## 4. Which files does a rule apply to?

| Filter | Example |
|---|---|
| Prefix (folder) | `logs/2025/november/` |
| Tag | `environment=development` |
| Size | Between 1,000 MB and 5,000 MB |
| No filter | The whole bucket |

You can combine prefix, tags and size in one rule.

> **Don't add `*` to a prefix.** Write `logs/2025/november/`. Lifecycle treats `*` as a normal character, not a wildcard.

## 5. Rules to remember

- An object must be at least **30 days** old before moving from Standard to Standard-IA or One Zone-IA.
- **90 and 180 days are minimum billing periods**, not waiting periods. A file can move from Standard to Glacier on day 1. If you delete it early, you still pay for 90 days (Glacier Instant and Flexible) or 180 days (Deep Archive).
- Objects under **128 KB** don't move by default, because the savings are too small.
- It isn't instant. S3 processes rules in the background, so changes can take a day or more to appear.
- It works inside one bucket. To copy to another bucket, use **replication**.
- With versioning on, expiring the current file only adds a **delete marker**. Add a separate rule for non-current versions, or you keep paying for them.
- Lifecycle doesn't delete a version that is still protected by **Object Lock**.
- Lifecycle can't be used on a bucket that has **MFA Delete** turned on.

## 6. Lifecycle or Intelligent-Tiering?

| | Lifecycle | Intelligent-Tiering |
|---|---|---|
| Who decides | You, by number of days | AWS, by how often each file is read |
| Direction | Down only | Down and back up |
| Deletes files | Yes | No |
| Extra cost | A fee for each object moved | A monthly monitoring fee per object |
| Best for | Known pattern: logs, backups, archives | Unknown pattern: data lakes, analytics, media |

You can use both: Intelligent-Tiering for storage, and a lifecycle rule to delete the files later.

## 7. Production example: application logs

| Age of the log | What happens |
|---|---|
| 0-30 days | Standard |
| 30-90 days | Standard-IA |
| 90-365 days | Glacier Flexible Retrieval |
| 1-7 years | Glacier Deep Archive |
| After 7 years | Deleted |

Save this as `lifecycle.json`:

```json
{
  "Rules": [
    {
      "ID": "app-logs",
      "Status": "Enabled",
      "Filter": {
        "Prefix": "logs/"
      },
      "Transitions": [
        {
          "Days": 30,
          "StorageClass": "STANDARD_IA"
        },
        {
          "Days": 90,
          "StorageClass": "GLACIER"
        },
        {
          "Days": 365,
          "StorageClass": "DEEP_ARCHIVE"
        }
      ],
      "Expiration": {
        "Days": 2555
      },
      "NoncurrentVersionExpiration": {
        "NoncurrentDays": 90
      },
      "AbortIncompleteMultipartUpload": {
        "DaysAfterInitiation": 7
      }
    }
  ]
}
```

| Setting | Meaning |
|---|---|
| `Days` | Days since the object was created |
| `GLACIER` | Glacier Flexible Retrieval |
| `2555` days | About 7 years |
| `NoncurrentDays` | Delete an old version 90 days after a newer one replaced it |
| `DaysAfterInitiation` | Clean up unfinished uploads after 7 days |

```bash
# 1. Save a copy of the current rules first
#    (an error that no lifecycle configuration exists means there are no rules yet)
aws s3api get-bucket-lifecycle-configuration --bucket awswithsandeep > lifecycle-backup.json

# 2. Apply the new rules
aws s3api put-bucket-lifecycle-configuration --bucket awswithsandeep \
  --lifecycle-configuration file://lifecycle.json
```

> **Warning:** the second command **replaces all existing rules** on the bucket. To keep the old rules, include them in `lifecycle.json`. Expiration deletes real data, so try it on a test bucket or a small prefix first.

## 8. Common mistakes

| Mistake | What happens |
|---|---|
| Writing `logs/*` as the prefix | The rule matches almost nothing |
| Leaving the filter empty by accident | The rule applies to the whole bucket |
| Forgetting non-current versions | Old versions stay, and you keep paying for them |
| Moving millions of small files | The fee for each move can be more than the savings |
| Applying a new file without the old rules | The old rules are removed |

## 9. Quick revision

- **Transition** moves files, and **expiration** deletes them.
- **Waterfall** means files only move to colder classes.
- **30 days** is the wait before IA. **90 and 180 days** are minimum billing periods.
- **Known pattern:** use Lifecycle. **Unknown pattern:** use Intelligent-Tiering.
- **Versioned bucket:** add a rule for non-current versions.

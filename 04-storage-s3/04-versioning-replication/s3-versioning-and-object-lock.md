# S3 Versioning and Object Lock

These features protect your files from being lost. **Versioning** keeps old copies, **Object Lock** stops anyone deleting them for a set time, and **MFA Delete** asks for a security code before a permanent delete.

Related notes: [s3-security.md](s3-security.md), [s3-encryption.md](s3-encryption.md), [s3-storage-classes.md](s3-storage-classes.md)

## Contents

- [1. Versioning](#1-versioning)
- [2. Delete marker](#2-delete-marker)
- [3. Object Lock](#3-object-lock)
- [4. MFA Delete](#4-mfa-delete)
- [5. Which one protects against what?](#5-which-one-protects-against-what)
- [6. Production examples](#6-production-examples)
- [7. Quick revision](#7-quick-revision)

## 1. Versioning

Versioning is like version history in Google Docs. Upload `tax.pdf` twice and S3 keeps both copies:

| Version | Status |
|---|---|
| Version 2 | **Current:** what people get by default |
| Version 1 | **Non-current:** kept, and can be restored |

Version numbers are simplified here. Real version IDs are long random text.

- Every upload of the same key creates a new version. Old versions are not overwritten.
- Versioning is set for the whole bucket and is off by default.
- Once turned on, it can only be **suspended**, never fully removed.
- **You pay for every version in full.** A 1 GB file saved 10 times costs 10 GB.
- Lifecycle rules can move or delete current and non-current versions.
- Replication, Object Lock and MFA Delete all need versioning.

```bash
# Turn on versioning
aws s3api put-bucket-versioning --bucket awswithsandeep \
  --versioning-configuration Status=Enabled

# Go back to an old version: copy it on top as the new current version
# (use quotes, and replace OLD_VERSION_ID; for files up to 5 GB)
aws s3api copy-object --bucket awswithsandeep --key tax.pdf \
  --copy-source "awswithsandeep/tax.pdf?versionId=OLD_VERSION_ID"
```

## 2. Delete marker

In a versioned bucket, a normal delete works like the Recycle Bin.

| What you do | What happens | Can you recover? |
|---|---|---|
| Delete **without** a version ID | S3 adds a **delete marker**. The file looks gone (404), but its versions remain | Yes, remove the marker |
| Delete **with** a version ID | That version is permanently removed | **No** |

```text
Before delete             After a normal delete

Version 2 (current)       Delete marker (current)  --> file shows 404
Version 1                 Version 2                --> still stored
                          Version 1                --> still stored
```

To undo a normal delete:

```bash
# 1. See all versions and delete markers
aws s3api list-object-versions --bucket awswithsandeep --prefix tax.pdf

# 2. Remove the marker, using ITS version ID
aws s3api delete-object --bucket awswithsandeep --key tax.pdf \
  --version-id DELETE_MARKER_VERSION_ID
```

> **Warning:** in step 2, use the ID listed under `DeleteMarkers`. If you use an ID listed under `Versions`, that copy is deleted permanently.

## 3. Object Lock

Object Lock is like a sealed time capsule. It follows **WORM**: Write Once, Read Many. You can read a locked version, but not change or delete it. Finance, insurance and healthcare companies use it to meet legal rules.

| Type | Who can remove it early? | Ends when | Use it for |
|---|---|---|---|
| **Governance mode** | Only people with `s3:BypassGovernanceRetention` | The period ends | Internal rules, testing |
| **Compliance mode** | **Nobody, not even root** | The period ends | Legal records |
| **Legal hold** | Anyone with `s3:PutObjectLegalHold` | Someone removes it | Court cases, investigations |

- **Retention period** is how long the version stays locked. Set a default for the bucket, or a separate one for each object.
- **Legal hold** has no end date and is separate from the retention period. A version can have both.
- Object Lock protects **versions**. A normal delete can still add a delete marker, but the locked data stays safe.
- Once Object Lock is on, you can't turn it off or suspend versioning for that bucket.

> **Warning:** test with governance mode and a short period. A mistake in compliance mode, such as 10 years instead of 10 days, can't be undone, and you keep paying for the storage.

## 4. MFA Delete

MFA (Multi-Factor Authentication) Delete is like needing an OTP for a bank transfer.

| Action | Needs an MFA code? |
|---|---|
| Permanently delete a version | Yes |
| Change the bucket's versioning state | Yes |
| Normal delete, which only adds a marker | No |

- Only the **root user** can turn it on or off, using the CLI, SDK or API. The console can't do it.
- It applies to the whole bucket, not to single objects.
- It **can't be used with lifecycle rules**, so many teams choose Object Lock instead.
- It works separately from Object Lock, and you can use both together.

## 5. Which one protects against what?

| Problem | Versioning | MFA Delete | Object Lock |
|---|---|---|---|
| Accidental overwrite or delete | Yes | Yes | Yes |
| Stolen login deletes old versions | No | Yes, unless the MFA device is stolen too | Yes in compliance mode. In governance mode, only if the login has no bypass permission |
| An admin deletes records too early | No | Partly | Yes, in compliance mode |

MFA Delete and Object Lock cover the first row because both need versioning turned on.

## 6. Production examples

| Example | What to use |
|---|---|
| App config files | Versioning, so a bad change can be rolled back |
| Database backups | Object Lock for 30 days, so ransomware can't delete them |
| Bank records | Object Lock in compliance mode for the legally required years |
| Cost control | A lifecycle rule that deletes non-current versions after 90 days |

## 7. Quick revision

- **Versioning** lets you undo.
- **Delete marker** only hides the file.
- **Deleting with a version ID** is permanent.
- **Object Lock** blocks deletion for a set time.
- **Governance** can be bypassed with permission, and **compliance** can't be bypassed by anyone.
- **Legal hold** has no end date.
- **MFA Delete** asks for a code before a permanent delete.

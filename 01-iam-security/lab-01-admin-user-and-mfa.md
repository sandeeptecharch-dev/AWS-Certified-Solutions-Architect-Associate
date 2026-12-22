# Lab 1: Open the badge office (admin user, group, MFA, password policy)

> **City analogy:** The master key (root) goes back in the safe. You print yourself a **named ID card** (an IAM user), put it in the **Admins department** (a group), add a **fingerprint check** (MFA) and post the **password rules** on the office wall.

**Time:** 25 minutes · **Cost:** free (IAM has no charge) · **Where:** AWS Management Console

> **Note on real-world practice:** For a team or a company, AWS recommends **IAM Identity Center** for people. For a personal learning account, one IAM admin user is the simplest way to stop using root, and it teaches every IAM building block.

## Step 1: Set the password policy
1. Sign in (root is fine for this lab only) → open **IAM** → **Account settings**.
2. Under **Password policy** → **Edit** → **Custom**.
3. Choose: minimum length **14**, require at least one **uppercase, lowercase, number and symbol**, **prevent reuse** of the last 5, **allow users to change their own password**.
4. **Save changes**.

> Why: the office wall now says "ID card PINs must be at least 14 characters". It applies to every IAM user in the account.

## Step 2: Create the Admins group
1. **IAM** → **User groups** → **Create group**.
2. Group name: `Admins`.
3. Attach the AWS managed policy **AdministratorAccess**.
4. **Create user group**.

## Step 3: Create your admin user
1. **IAM** → **Users** → **Create user**.
2. User name: e.g. `city-admin` (use your own name, one person = one user).
3. Tick **Provide user access to the AWS Management Console** → **I want to create an IAM user** → custom password. Untick "must create a new password" only if you set a strong one now.
4. **Next** → **Add user to group** → tick **Admins** → **Next** → **Create user**.
5. Copy the **Console sign-in URL** shown (looks like `https://<account-id>.signin.aws.amazon.com/console`). Bookmark it.

**Check:** open the user → **Permissions** tab. You should see `AdministratorAccess` listed as *Attached via group Admins*, not attached directly.

## Step 4: Turn on MFA for the new user
1. Open the user → **Security credentials** tab → **Assign MFA device**.
2. Choose **Passkey or security key** (best) or **Authenticator app**.
3. Finish the prompts. You can register up to 8 MFA devices.

## Step 5: (Optional) Create an account alias
**IAM** → **Dashboard** → **AWS Account** → **Account alias** → **Create** (e.g. `my-city-lab`). Your sign-in URL becomes `https://my-city-lab.signin.aws.amazon.com/console`. Must be globally unique.

## Step 6: Switch to your new ID card
1. **Sign out** of root.
2. Open your bookmarked sign-in URL, sign in as `city-admin` with password + MFA.
3. Open **CloudShell** and run:

```bash
aws sts get-caller-identity
```

The ARN should now end in `:user/city-admin`, not `:root`. From today, root stays in the safe.

## Step 7: Prove that a new user has zero permissions
1. As `city-admin`, create another user `city-trainee` with console access but **do not** add it to any group or attach any policy.
2. Open a private browser window, sign in as `city-trainee`, open **EC2** or **S3**.
3. You will see **"You are not authorized"** / **API error** messages everywhere.

> Why: **implicit deny**. A brand-new ID card opens no doors until a policy says so.

4. Back as `city-admin`, delete `city-trainee` (**Users** → select → **Delete**).

## Reflect
- Why attach `AdministratorAccess` to a **group** instead of directly to the user?
- What can `city-admin` still **not** do that root can? (Hint: close the account, change the support plan.)
- Where would you look to see if every user has MFA? (Lab 3 answers this.)

Next: [Lab 2: Read and test the rulebook](lab-02-policies-and-simulator.md)

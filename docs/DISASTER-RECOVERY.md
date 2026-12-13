# If something goes very wrong

Who decides: the admin boss. Nobody restores over the live database. How to rebuild step by step: `RESTORE.md`.

## Copies (the 3-2-1 plan)
| Copy | Where | Needs the owner's computer | State on 13 December 2026 |
|---|---|---|---|
| The live school | Supabase | no | running |
| Encrypted daily copy | owner's computer | yes | running, every day 12:30 |
| Encrypted cloud copy | private Cloudflare R2 bucket | no | prepared in `cloud-backup/`, needs the owner's yes |
| Disconnected copy | USB stick, with the newest copy once a month | to write it | to start |

The most that can be lost is one day of data. A full rebuild has not been timed yet.

## The recovery key
A copy opens only with the recovery key. Anyone who has the key **and** a copy can read everything. So:
1. Keep the key and the copies apart. Never on the same stick, never in the cloud folder, email, chat or this repository.
2. Two sticks, in two different places (for example a home safe, and a bank box or a trusted relative). Write only "SeastackSchool key" and the date on them.
3. Put the key file at the top of each stick. Double-click `Check a recovery key` in `SeastackSchool Backups`. It must say WORKS for **each** stick.
4. Only then delete `RECOVERY-KEY-move-to-a-USB-stick.pem` from the computer and empty the Recycle Bin. The daily copy goes on working: it uses its own locked key for this Windows user.
5. Check both sticks every six months, and after every new key.

**A stick is lost or stolen:** check the other one, make a new second stick from it, and if a copy could be in the same hands, make new keys (below).
**New keys:** old copies need the old key. Make the new pair in a new folder, publish `db-backup` with the new public half, take and test a copy, and keep the old key until the last old copy has expired (12 months).

## What happened, and what to do
| What happened | First step | Then |
|---|---|---|
| A wrong change or deletion in the data | Stop the timed job or close the page that did it | Open yesterday's copy on the computer, take back only the lost rows, with a second look |
| A bad new version of the website | Publish the previous version from the repository | Data is not touched |
| Supabase does not answer | Check status.supabase.com. Wait if it is short | More than a day: rebuild in a new project from the newest copy |
| The Supabase project or account is lost | Write to Supabase | Rebuild in a new project |
| Somebody got into an account | Change the password and second step, end all sign-ins, change the secret keys (Claude, email, Stripe) | Find out what was read. People whose data was read must be told; the law sets a time for this, so ask a lawyer the same day |
| The owner's computer is lost | Nothing is lost online. Change the passwords used on it | Set up the daily copy on a new computer with the recovery key |
| The owner's computer **and** Supabase are lost | Cloud copy or USB copy, with a key stick | This is why the cloud copy is needed |

## After a rebuild
- **Deleted people.** An older copy can still hold somebody who deleted their account after it was made. Before opening the rebuilt school, delete those accounts again. The list must come from newer copies or emails: the school does not keep a separate list yet.
- Compare row counts, test one sign-in, one lesson, one booking and one message.
- Turn off emails and timed jobs until that is done, so nobody gets old reminders.

## Alerts
The computer reports every copy to the school. The admin boss gets an alert and an email when a copy fails, or when the last good copy of a place is more than 36 hours old. If the live school itself is down it cannot send this alert: look at `STATUS.txt` on the computer.

## Full rehearsal in a separate database (prepared, not done)
A throwaway database on the computer is rebuilt from the copy and compared every time: passed. Still to do, with the owner's yes:
1. The owner approves one extra, empty Supabase project named `seastackschool-rehearsal` (first check whether the free plan allows another one; nothing is bought).
2. Rebuild it from the newest copy with `RESTORE.md` steps 3 to 6. Emails, timed jobs and secret keys stay out. The website is never pointed at it.
3. Compare every table and function, sign in with one staff test account, and write down how long it took.
4. Delete the project the same day, because it holds real people's data.

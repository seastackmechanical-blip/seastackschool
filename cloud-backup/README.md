# Second backup, independent of the owner's computer (prepared, not switched on)

Every day at 09:15 UTC a small Cloudflare program fetches the encrypted copy and keeps it in a private R2 bucket. It works when the computer is off, broken or stolen. Neither Cloudflare nor the program can open a copy.

## What the owner approves first
- Turning on R2 in Cloudflare. It has a free allowance, but Cloudflare asks for a payment card. One copy is about 0.6 MB and at most about 35 are kept, so the use is far below the allowance. Check the price page on the day.
- The program `seastackschool-backup` and the private bucket `seastackschool-backups`.

## Steps
1. Owner: turn on R2 in the Cloudflare account and create the private bucket `seastackschool-backups`. No public address.
2. Make a separate signing key (`node cloud-backup/make-key.mjs`). It prints the public half and saves the private half for step 4. This key can only ask for an encrypted copy. It cannot open one.
3. Put the public half in `SIGN_CLOUD` in `supabase/functions/db-backup/index.ts` and publish that function.
4. Owner: `npx wrangler deploy` in this folder, then `npx wrangler secret put SIGN_KEY` and paste the private half. Delete the file after that.
5. Expiry rules on the bucket: `daily/` 14 days, `weekly/` 56 days, `monthly/` 365 days. These are the same periods as on the computer.
6. Bucket lock on `daily/` 13 days, `weekly/` 55 days, `monthly/` 364 days, so that nobody, not even with the owner's password, can delete a young copy.
7. Run it once by hand, download the file and run `node scripts/backup-restore-test.mjs <file>`. It must say RESTORED, EVERYTHING THE SAME.

From then on the school warns the admin boss when the cloud copy fails or is more than 36 hours old.
To stop it: delete the worker and empty `SIGN_CLOUD`.

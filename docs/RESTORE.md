# Bringing SeastackSchool back from a backup

Copies are made every day by the owner's computer (`scripts/backup-fetch.mjs`). They are in `SeastackSchool Backups\copies` as `school-DATE.ssb`. `STATUS.txt` in the same folder shows the last result.

A copy is encrypted before it leaves Supabase. It opens only with the key on the owner's computer (that Windows user only) or the recovery key file kept on a USB stick. **If both are lost, no copy can be opened.**

## What is in a copy
All school tables, access rules, functions, timed jobs, sign-ins (passwords stay scrambled) and uploaded files, up to 60 MB of files.

## What is not in a copy
- Secret keys of the site (Claude, email, Stripe). Create them again and enter them in Supabase.
- Supabase settings: Google sign-in, email templates, site address, custom domain.
- The website code and the server functions. They are in this repository.
- Lessons exist in the database, so they are in the copy.

## Check a copy (no risk, nothing live is touched)
1. `npm i --no-save @electric-sql/pglite`
2. `node scripts/backup-restore-test.mjs` for the newest copy, or add the file name, then the recovery key file.
3. It must end with "RESTORED, EVERYTHING THE SAME".

Do this once a month and after every database change.

## Real restore
1. Do not delete or change the damaged project. Pause it if it is doing harm.
2. The owner creates a new, empty Supabase project.
3. Turn on the extensions pg_cron and pg_net.
4. Open the copy with `open()` from `scripts/backup-lib.mjs`. Run the parts in this order, the same as the test script does: the structure up to the first foreign key, the sign-ins (`auth.users`, then `auth.identities`), the school tables, the rest of the structure, the number counters, then the timed jobs.
5. Compare the row counts and fingerprints, as the test script does.
6. Upload the files to the storage buckets with the same names.
7. Put the server functions back from `supabase/functions` and enter the secret keys.
8. Set sign-in settings again, then change the project address and public key in the website and publish.
9. Test one sign-in, one lesson and one booking before opening the site.

Step 4 has been tested on a throwaway database only, never yet on a second Supabase project.

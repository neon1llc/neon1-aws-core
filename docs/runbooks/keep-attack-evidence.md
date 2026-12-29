# Keep evidence of an attack

The Privacy Policy promises security logs are kept 90 days, or up to a year if they show an attack. Logs expire after 90 days on their own. Anything kept longer goes in one place, which expires it after 365 days.

1. Copy only the log lines that show the attack (times, addresses, requests) into a file. Leave other visitors out. **Check:** Every line belongs to the attack. **Undo:** Delete the file.
2. Upload it: `aws s3 cp attack.json s3://neon1-attack-evidence-<account-id>/manual/$(date +%F)-attack.json --profile neon1`. **Check:** `aws s3api head-object` shows an `Expiration` about 365 days out. **Undo:** `aws s3 rm` the object.
3. Delete local copies. Keep no other copy in mail, notes, or a repository, except what was sent to the attacking network's abuse contact. **Check:** Only the bucket holds the lines. **Undo:** No change.

Evidence that Amplify saves on its own goes to that environment's Amplify evidence bucket and expires the same way. Copy production log lines only to the bucket above, which no dev role is granted.

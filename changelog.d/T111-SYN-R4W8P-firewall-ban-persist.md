### Security

- **Firewall bans survive a restart (T111-SYN-R4W8P).** `AppFirewall` now stores permanent and temporary bans in the KV store (`DictStore`) on issue and removes the row on lift or expiry, and reloads them in `_ready`. Closes the restart half of issue #406.

# Let this machine into another host

`Add-SshHostKey.ps1` puts this machine's public key on another host. You type the password once; later logins need none.
It ends with such a login as proof. `-System linux` is for a Linux host.

```powershell
powershell -ExecutionPolicy Bypass -File windows\scripts\host\Add-SshHostKey.ps1 -HostName <host> -User <user>
```

- The password of a Microsoft account is the account's, not the PIN, and its user name is the mail address.
- For an administrator, sshd reads only `%ProgramData%\ssh\administrators_authorized_keys`, and only while no other
  account may write it. The script handles both.
- A login by key opens no Windows credential store, so `gh` there may say it is logged out.

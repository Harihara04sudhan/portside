# Security policy

Portside reads process and socket information on your Mac and can send signals to your own processes, so security reports are taken seriously.

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's private vulnerability reporting instead: go to the **Security** tab of this repository and choose **Report a vulnerability**.

Include what you found, how to reproduce it, and the impact you expect. You should get a reply within a week.

## In scope

- Stopping a process other than the one shown, for example through pid reuse.
- Portside making any network connection.
- Output that hides or understates a server reachable from the network.
- Anything that lets another user or a web page influence what Portside does.

## Supported versions

Only the latest release on `main` receives fixes.

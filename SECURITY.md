# Security

Any app or web page can open a `multiplexer-links://` link, so these count as vulnerabilities:

- A link that runs a command other than Neovim, or starts a script, app or installer.
- A link that reaches a machine you didn't list in `remoteHosts`, or a socket another user owns.
- A file name, session or host that escapes its quoting, on this Mac or on a remote one.

Report one privately. Open this repository's **Security** tab on GitHub and select **Report a vulnerability**. Include the link, your multiplexer and what it ran.

I maintain this alone in my free time. Only the latest release gets fixes.

# Security

Shellet sees and controls people's computers, so security problems get priority over
everything else.

## Reporting a problem

Please don't open a public issue. Report it privately through GitHub instead: go to the
repository's **Security** tab and choose **Report a vulnerability**.

Include what you found, how to reproduce it, and what someone could do with it. You'll
get a reply within 7 days. Once a fix ships, you'll be credited in the release notes
unless you'd rather not be.

## What counts

- Anything that exposes saved passwords, or sends them anywhere they shouldn't go.
- Connecting to a Mac without the user's credentials, or to a different Mac than the one
  they picked.
- Weaknesses in how the VNC or SSH connections are set up or checked.
- Problems in `shellet-tool` (Shellet Tools) that would let something else on the Mac
  misuse it.

Bugs in macOS Screen Sharing or Remote Login themselves should go to Apple.

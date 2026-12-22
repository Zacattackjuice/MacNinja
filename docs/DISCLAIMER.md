# Disclaimer

MacNinja is free, open-source software provided **“as is”**, without warranty
of any kind, express or implied, including merchantability, fitness for a
particular purpose and non-infringement. **You use MacNinja entirely at your
own risk.**

To the maximum extent permitted by applicable law, the MacNinja authors,
copyright holders and contributors are **not liable** for any claim, damages
or other liability — whether in contract, tort or otherwise — arising from,
out of or in connection with MacNinja or its use, including loss or damage to
data, files, applications, settings, configuration profiles, model files,
network access or system availability, even if advised of the possibility of
such damages.

## Things to know before using it

- **Cleanup and uninstall tools delete files.** Review every selection and keep
  backups. Deleted files may not be recoverable.
- **Web Connections makes privileged network changes** when you enable
  host-wide protection: it edits `/etc/hosts` and loads a macOS packet-filter
  (`pf`) anchor after asking for administrator authorisation. Review your rules
  before enabling it.
- **Apple Intelligence removal changes system settings and models.** It asks
  macOS to install a configuration profile and requests deletion of downloaded
  Apple Intelligence models through Apple’s asset service. Some Apple features
  stop working while it is off, and turning it back on requires removing the
  profile in System Settings.
- **Unsigned / ad-hoc build.** MacNinja is not notarised by Apple. Verify the
  release checksum published on the official release channel before installing.
- **No affiliation.** MacNinja is not affiliated with, endorsed by or sponsored
  by Apple Inc., PureMac, PureFence, RemoveMacAI, pared or Phosphor Icons.
  Apple, macOS, Apple Intelligence, Siri and other Apple marks are trademarks
  of Apple Inc.

You are responsible for reviewing every change before applying it, keeping
backups, and using the software in compliance with applicable laws and
licences. Third-party MIT licence notices are in
[`THIRD-PARTY-NOTICES.txt`](THIRD-PARTY-NOTICES.txt) (also bundled inside the
app under Settings → About).

Nothing here limits rights that cannot be limited under applicable law.

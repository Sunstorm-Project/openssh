# Solaris 7 SPARC testing

OpenSSH 10.6p2 was built with GCC 15.3, OpenSSL 3.5.9 and the libsolcompat qualification runtime. The package was installed with dependency checks enabled on an emulated SPARCstation 4.

- The upgrade preserved the existing host public keys and server configuration byte for byte.
- The pre-authentication child completed SSH key exchange with privilege separation enabled.
- The packaged service restarted twice. A fresh connection authenticated with a dedicated test public key and ran a command after each restart. A client with no key was refused under the guest's public-key-only test policy.

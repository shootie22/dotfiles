# SSH key exchange: post-quantum hybrids only (~/git/plan-crypto-sweep.md, A3).
#
# OpenSSH 10 already prefers mlkem768x25519, but would still agree to a
# classical exchange (curve25519, ECDH) if a client asked for one, and a
# session like that can be recorded today and decrypted later. With this,
# sshd offers only the hybrids:
#   mlkem768x25519-sha256   ML-KEM-768 + X25519 (OpenSSH 9.9 and newer)
#   sntrup761x25519-sha512  NTRU Prime + X25519 (OpenSSH 8.5 to 9.8), both names
# Tested on dell first (2026-12-03): the workstation and Shelly on the phone
# connect, a classical-only client is refused.
{ ... }:
{
  services.openssh.settings.KexAlgorithms = [
    "mlkem768x25519-sha256"
    "sntrup761x25519-sha512"
    "sntrup761x25519-sha512@openssh.com"
  ];
}

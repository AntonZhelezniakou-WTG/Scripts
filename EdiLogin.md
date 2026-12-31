# EdiLogin and the edi token

## Token

- **The edi token**: the ediProd commands read the token of the edi CLI with `Read-EdiToken` (`Common/Pave.ps1`), as edi 2.10 reads it: `%USERPROFILE%\.glow\token-encrypted.json` (AES-256-GCM), with its key in the Windows Credential Manager (the generic credential `token-cache:<SHA-256 of the lowercase path of the file>.@wtg/glow-client`, which edi writes with `@napi-rs/keyring`), or else `token.json` of earlier edi versions.
- In Linux under WSL, `Common/EdiTokenBridge.ps1` gives the token file and its key, and `EdiLogin` starts `login-a edi` ([Common/Platform.md](Common/Platform.md)).
- `EdiLogin -Force` deletes both files before the sign-in, as edi does when it discards a token, and restores them when the sign-in fails.
- When edi changes its token storage, change `Read-EdiToken`, `EdiLogin.ps1`, and `rboard` of the ediTUI repository.

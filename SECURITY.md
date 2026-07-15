# Security

IconFit for Mac modifies Finder metadata on application bundles. It must not replace executable code, bundled icon resources, signatures, ownership, or application permissions.

Icon sources must come from explicit bundle declarations; arbitrary resource-file fallback is prohibited. Restore and rollback operations must verify IconFit's recorded resource-fork fingerprint before removing a custom icon.

Please report vulnerabilities privately to the project maintainers rather than opening a public issue. A dedicated security contact will be added before the first public release.

### Security

- **Red-team hardening (T108-SYN-07RZJ).** RPC handlers now take the sender peer from Godot's RPC layer instead of the payload, webhook signatures cover the timestamp so envelopes cannot be replayed with a fresh `t=`, password salts and session tokens use `Crypto`, login and register bound account id and password length, and the agent control surface escapes agent fields before writing HTML.

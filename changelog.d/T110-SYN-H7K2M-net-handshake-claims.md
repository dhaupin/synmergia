### Security

- **NetSession handshake claims (T110-SYN-H7K2M).** The host refuses a hello that claims the host's own body id, a body id another connected peer already claimed, or a body id longer than 64 characters. `bind_seat_body` refuses a body another peer already holds. Closes the duplicate-claim half of issue #407.

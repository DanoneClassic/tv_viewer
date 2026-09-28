/// The one wire protocol version (docs/protocol.md): HELLO/HELLO_ACK `protocolVersion` and the
/// media header `ver`. The composition root passes it to the domain's `SenderIdentity`.
public enum ProtocolVersion {
    public static let current = 1
}

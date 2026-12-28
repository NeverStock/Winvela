"""Allow FreeRDP 3.35 to take a connected datagram FD, just like TCPConnect.
The application owns the FD until freerdp_free. The worker owns its duplicate.
Keep this local, auditable patch separate from ordinary RDPEUDP and RD Gateway.
"""
from pathlib import Path

root = Path("src/freerdp-3.35.0")
def patch(name, old, new):
    path = root / name
    text = path.read_text()
    if new in text:
        return
    if text.count(old) != 1:
        raise SystemExit("Unexpected FreeRDP VPN integration point in " + name)
    path.write_text(text.replace(old, new))

# Consume one reserved ABI slot. A negative value forbids any UDP transport.
patch("include/freerdp/transport_io.h", "UINT64 reserved[64 - 12];",
      "INT64 WinvelaDatagram; /* 0 native, -1 disabled, otherwise fd + 1 */\n\t\tUINT64 reserved[64 - 13];")
core = "libfreerdp/core/"
patch(core+"multitransport.c", "else if (!transport_get_peer_address(rdp->transport, &address, &addressLength) &&",
"""else if (rdp->io && rdp->io->WinvelaDatagram)
	{
		/* An in-process VPN has no OS route. Never resolve the PC outside it. */
		if (rdp->io->WinvelaDatagram < 1)
			return multitransport_decline(multi, reqId);
		const int fd = WINPR_ASSERTING_INT_CAST(int, rdp->io->WinvelaDatagram - 1);
		memcpy(&address, &fd, sizeof(fd));
		addressLength = 0;
	}
	else if (!transport_get_peer_address(rdp->transport, &address, &addressLength) &&""")
patch(core+"rdpudp.c", "#include \"rdpudp.h\"", "#include <fcntl.h>\n#include \"rdpudp.h\"")
patch(core+"rdpudp.c", "udp->sockfd = _socket(addr->sa_family, SOCK_DGRAM, IPPROTO_UDP);",
"""if (addrlen == 0)
	{
		int fd = -1;
		memcpy(&fd, addr, sizeof(fd));
		udp->sockfd = (SOCKET)fcntl(fd, F_DUPFD_CLOEXEC, 0);
	}
	else
		udp->sockfd = _socket(addr->sa_family, SOCK_DGRAM, IPPROTO_UDP);""")
patch(core+"rdpudp.c", "if (_connect(udp->sockfd, addr, WINPR_ASSERTING_INT_CAST(int, addrlen)) != 0)",
      "if (addrlen && _connect(udp->sockfd, addr, WINPR_ASSERTING_INT_CAST(int, addrlen)) != 0)")

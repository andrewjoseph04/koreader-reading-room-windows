from __future__ import annotations

import argparse
import concurrent.futures
import ipaddress
import socket
import sys


def is_private_v4(address: ipaddress.IPv4Address) -> bool:
    return address.is_private and not address.is_loopback and not address.is_link_local


def scan_address(host: str, port: int, timeout: float) -> str | None:
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return host
    except OSError:
        return None


def main() -> int:
    parser = argparse.ArgumentParser(description="Find reachable Kindle SSH endpoints on local private networks.")
    parser.add_argument("--port", type=int, default=2222)
    parser.add_argument("--timeout", type=float, default=0.6)
    parser.add_argument("networks", nargs="*")
    args = parser.parse_args()

    hosts: set[str] = set()
    for value in args.networks:
        try:
            interface = ipaddress.ip_interface(value)
        except ValueError:
            print(f"Skipping invalid IPv4 network: {value}", file=sys.stderr)
            continue
        network = interface.network
        if not isinstance(network, ipaddress.IPv4Network):
            continue
        if not is_private_v4(network.network_address):
            continue
        if network.num_addresses > 1024:
            network = ipaddress.ip_network(f"{interface.ip}/24", strict=False)
            print(f"Scanning {network} around this computer within the larger local subnet", file=sys.stderr)
        hosts.update(str(host) for host in network.hosts() if is_private_v4(host))

    if not hosts:
        print("No scannable private IPv4 hosts were supplied.", file=sys.stderr)
        return 2

    with concurrent.futures.ThreadPoolExecutor(max_workers=96) as pool:
        futures = [pool.submit(scan_address, host, args.port, args.timeout) for host in sorted(hosts)]
        for future in concurrent.futures.as_completed(futures):
            result = future.result()
            if result:
                print(result, flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

package com.niceledlamps

/** Local network helpers that Android has no Java API for. */
object ArpLookup {
    init {
        System.loadLibrary("arp_lookup")
    }

    /** Devices the phone has resolved, one `ip|mac` per line. */
    external fun dumpNeighbors(): String

    /** Makes the phone resolve every address in the range. Returns 0 or an errno. */
    external fun sweep(interfaceName: String, first: Long, last: Long): Int

    /** The addresses, one per line, that accept a TCP connection on the port. */
    external fun openPorts(interfaceName: String, addresses: String, port: Int, timeoutMs: Int): String
}

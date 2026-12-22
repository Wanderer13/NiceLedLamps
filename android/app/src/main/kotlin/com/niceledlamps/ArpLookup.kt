package com.niceledlamps

object ArpLookup {
    init {
        System.loadLibrary("arp_lookup")
    }

    external fun dumpNeighbors(): String
}

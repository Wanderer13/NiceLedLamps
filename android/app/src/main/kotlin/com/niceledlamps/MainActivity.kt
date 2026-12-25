package com.niceledlamps

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.ConnectException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.MulticastSocket
import java.net.NetworkInterface
import java.net.Socket
import java.net.SocketException
import java.net.SocketTimeoutException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null
    private var wifiBindCount = 0
    private var localNetworkResult: MethodChannel.Result? = null

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val cached = FlutterEngineCache.getInstance().get(ENGINE_ID)
        if (cached != null) return cached
        val engine = FlutterEngine(applicationContext)
        FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
        return engine
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onPause() {
        super.onPause()
        keepEngineAwake()
    }

    override fun onStop() {
        super.onStop()
        keepEngineAwake()
    }

    override fun onDestroy() {
        keepEngineAwake()
        releaseMulticastLock()
        super.onDestroy()
    }

    private fun keepEngineAwake() {
        if (!LampKeepAliveService.isRunning) return
        flutterEngine?.lifecycleChannel?.appIsResumed()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        InfraredChannel.register(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "niceledlamps/keep_alive")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val count = call.argument<Int>("count") ?: 1
                        LampKeepAliveService.start(applicationContext, count)
                        requestBatteryExemptionOnce()
                        result.success(null)
                    }
                    "stop" -> {
                        LampKeepAliveService.stop(applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "niceledlamps/wifi")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    "requestLocalNetwork" -> requestLocalNetworkAccess(result)
                    "acquireMulticast" -> {
                        acquireMulticastLock()
                        result.success(null)
                    }
                    "releaseMulticast" -> {
                        releaseMulticastLock()
                        result.success(null)
                    }
                    "wifiInfo" -> result.success(readWifiInfo())
                    "vpnBlocksWifi" -> result.success(vpnBlocksWifi())
                    "arpTable" -> result.success(readArpTable())
                    "bindWifi" -> result.success(bindWifiNetwork())
                    "unbindWifi" -> {
                        unbindWifiNetwork()
                        result.success(null)
                    }
                    "sweepLan" -> {
                        val prefix = call.argument<String>("prefix") ?: ""
                        val phoneIp = call.argument<String>("phoneIp") ?: ""
                        val prefixLength = call.argument<Int>("prefixLength") ?: 24
                        Thread {
                            try {
                                val neighbors = sweepLan(prefix, phoneIp, prefixLength)
                                runOnUiThread { result.success(neighbors) }
                            } catch (error: Exception) {
                                runOnUiThread {
                                    result.error("sweep_failed", error.message, null)
                                }
                            }
                        }.start()
                    }
                    "lanName" -> {
                        val ip = call.argument<String>("ip") ?: ""
                        Thread {
                            val name = lookupLanName(ip)
                            runOnUiThread { result.success(name) }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestLocalNetworkAccess(result: MethodChannel.Result) {
        // The Play build targets SDK 36, where Android grants local access by itself.
        if (!BuildConfig.FULL_LAN_SCAN || Build.VERSION.SDK_INT < 36) {
            result.success(true)
            return
        }
        if (checkSelfPermission("android.permission.ACCESS_LOCAL_NETWORK") ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        localNetworkResult?.success(false)
        localNetworkResult = result
        requestPermissions(arrayOf("android.permission.ACCESS_LOCAL_NETWORK"), 42)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 42) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == android.content.pm.PackageManager.PERMISSION_GRANTED
        localNetworkResult?.success(granted)
        localNetworkResult = null
    }

    private fun readWifiInfo(): Map<String, Any> {
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val connectivity = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val wifiNetwork = findWifiNetwork(connectivity)
        val link = connectivity.getLinkProperties(wifiNetwork ?: connectivity.activeNetwork)

        var ip = ""
        var prefix = 24
        var gateway = ""
        link?.linkAddresses?.forEach { address ->
            val inet = address.address
            if (inet is Inet4Address && !inet.isLoopbackAddress) {
                ip = inet.hostAddress ?: ""
                prefix = address.prefixLength
            }
        }
        link?.routes?.forEach { route ->
            val hop = route.gateway
            if (route.isDefaultRoute && hop is Inet4Address) {
                val candidate = hop.hostAddress ?: ""
                if (candidate.isNotBlank() && candidate != "0.0.0.0") {
                    gateway = candidate
                }
            }
        }

        val capabilities = wifiNetwork?.let { connectivity.getNetworkCapabilities(it) }
        val networkSsid = if (Build.VERSION.SDK_INT >= 29) {
            (capabilities?.transportInfo as? WifiInfo)?.ssid
        } else {
            null
        }
        var ssid = cleanSsid(networkSsid ?: "")
        if (ssid.isBlank()) {
            @Suppress("DEPRECATION")
            ssid = cleanSsid(wifi.connectionInfo?.ssid ?: "")
        }

        if (ip.isBlank() || looksLikeTunnel(wifiNetwork, connectivity, ip)) {
            val wlan = readWlanAddress()
            if (wlan != null) {
                ip = wlan.first
                prefix = wlan.second
            }
        }
        if (ip.isBlank()) {
            @Suppress("DEPRECATION")
            val packed = wifi.connectionInfo?.ipAddress ?: 0
            if (packed != 0) {
                ip = packedToIp(packed)
            }
        }
        if (gateway.isBlank() || gateway == "0.0.0.0") {
            @Suppress("DEPRECATION")
            val packedGateway = wifi.dhcpInfo?.gateway ?: 0
            if (packedGateway != 0) {
                gateway = packedToIp(packedGateway)
            }
        }
        if (gateway == "0.0.0.0") {
            gateway = ""
        }

        return mapOf(
            "ssid" to ssid,
            "ip" to ip,
            "gateway" to gateway,
            "prefix" to prefix,
        )
    }

    private fun findWifiNetwork(connectivity: ConnectivityManager): Network? {
        connectivity.allNetworks.forEach { network ->
            val capabilities = connectivity.getNetworkCapabilities(network) ?: return@forEach
            if (capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            ) {
                return network
            }
        }
        return null
    }

    private fun cleanSsid(raw: String): String {
        val value = raw.trim('"')
        return if (value.isBlank() || value == "<unknown ssid>" || value == "0x") "" else value
    }

    private fun looksLikeTunnel(
        wifiNetwork: Network?,
        connectivity: ConnectivityManager,
        ip: String,
    ): Boolean {
        if (wifiNetwork == null) return true
        val capabilities = connectivity.getNetworkCapabilities(wifiNetwork)
        if (capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true) return true
        val wlan = readWlanAddress() ?: return false
        return ip != wlan.first
    }

    private fun readWlanAddress(): Pair<String, Int>? {
        return try {
            val interfaces = NetworkInterface.getNetworkInterfaces() ?: return null
            for (networkInterface in interfaces) {
                val name = networkInterface.name.lowercase()
                if (!name.contains("wlan") && !name.contains("wifi") && !name.contains("eth")) {
                    continue
                }
                for (address in networkInterface.interfaceAddresses) {
                    val inet = address.address
                    if (inet is Inet4Address && !inet.isLoopbackAddress) {
                        return inet.hostAddress.orEmpty() to address.networkPrefixLength.toInt()
                    }
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun packedToIp(packed: Int): String {
        return listOf(
            packed and 0xff,
            packed shr 8 and 0xff,
            packed shr 16 and 0xff,
            packed shr 24 and 0xff,
        ).joinToString(".")
    }

    /** Always empty in the Play build: Android hides the table from targetSdk 32 on. */
    private fun readArpTable(): List<Map<String, String>> {
        if (!BuildConfig.FULL_LAN_SCAN) return emptyList()
        val merged = LinkedHashMap<String, Map<String, String>>()
        for (entry in readNetlinkNeighbors() + readProcArp() + readIpNeigh()) {
            val ip = entry["ip"] ?: continue
            if (!ip.contains('.')) continue
            merged.putIfAbsent(ip, entry)
        }
        val result = merged.values.toList()
        Log.i("LedLan", "neighbors=${result.size} $result")
        return result
    }

    private fun readNetlinkNeighbors(): List<Map<String, String>> {
        return try {
            ArpLookup.dumpNeighbors()
                .lineSequence()
                .mapNotNull { line ->
                    val parts = line.split('|')
                    if (parts.size != 2) return@mapNotNull null
                    val ip = parts[0].trim()
                    val mac = parts[1].trim()
                    if (!isUnicastNeighbor(ip, mac)) {
                        return@mapNotNull null
                    }
                    mapOf("ip" to ip, "mac" to mac)
                }
                .toList()
        } catch (error: Throwable) {
            Log.w("LedLan", "netlink neighbors failed: ${error.message}")
            emptyList()
        }
    }

    private fun readProcArp(): List<Map<String, String>> {
        val file = File("/proc/net/arp")
        return try {
            file.readLines().drop(1).mapNotNull { line ->
                val parts = line.trim().split(Regex("\\s+"))
                if (parts.size < 4) return@mapNotNull null
                val ip = parts[0]
                val mac = parts[3]
                if (mac == "00:00:00:00:00:00") return@mapNotNull null
                mapOf("ip" to ip, "mac" to mac)
            }
        } catch (error: Exception) {
            Log.w("LedLan", "proc arp failed: ${error.message}")
            emptyList()
        }
    }

    private fun readIpNeigh(): List<Map<String, String>> {
        return try {
            val process = ProcessBuilder("/system/bin/ip", "neigh", "show").start()
            val lines = process.inputStream.bufferedReader().readLines()
            val errors = process.errorStream.bufferedReader().readText()
            process.waitFor()
            Log.i("LedLan", "ip neigh lines=${lines.size} err=$errors")
            lines.mapNotNull { line ->
                val parts = line.trim().split(Regex("\\s+"))
                val ip = parts.firstOrNull() ?: return@mapNotNull null
                val macIndex = parts.indexOf("lladdr")
                if (macIndex < 0 || macIndex + 1 >= parts.size) return@mapNotNull null
                val mac = parts[macIndex + 1]
                if (mac == "00:00:00:00:00:00") return@mapNotNull null
                mapOf("ip" to ip, "mac" to mac)
            }
        } catch (error: Exception) {
            Log.w("LedLan", "ip neigh failed: ${error.message}")
            emptyList()
        }
    }

    private fun bindWifiNetwork(): Boolean {
        val connectivity = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val wifiNetwork = findWifiNetwork(connectivity) ?: return false
        synchronized(this) {
            val bound = connectivity.bindProcessToNetwork(wifiNetwork)
            if (bound) wifiBindCount++
            Log.i("LedLan", "process wifi bind=$bound count=$wifiBindCount network=$wifiNetwork")
            return bound
        }
    }

    private fun unbindWifiNetwork() {
        val connectivity = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        synchronized(this) {
            if (wifiBindCount > 0) wifiBindCount--
            Log.i("LedLan", "process wifi unbind count=$wifiBindCount")
            if (wifiBindCount == 0) {
                connectivity.bindProcessToNetwork(null)
            }
        }
    }

    private fun sweepLan(
        prefix: String,
        phoneIp: String,
        prefixLength: Int,
    ): List<Map<String, String>> {
        val bound = bindWifiNetwork()
        acquireMulticastLock()
        Log.i("LedLan", "wifi bind=$bound prefix=$prefixLength phone=$phoneIp")
        val found = ConcurrentHashMap<String, MutableMap<String, String>>()
        val scanPrefix = scanPrefixLength(prefixLength)
        try {
            val hosts = lanHosts(phoneIp, prefix, scanPrefix)
            if (!BuildConfig.FULL_LAN_SCAN) {
                // Lamps first: they answer on their own port and may ignore the other probes.
                findOpenPort(hosts, LAMP_PORT, bound, found, lamp = true)
                if (vpnBlocksWifi()) {
                    // Only sockets tied to the Wi-Fi interface get past the VPN.
                    for (port in VPN_PROBE_PORTS) findOpenPort(hosts, port, bound, found)
                    return found.values.toList()
                }
                probeHosts(hosts, found, threads = 96)
            } else if (sweepWifiInterface(hosts, phoneIp, prefix, scanPrefix, found)) {
                if (vpnBlocksWifi()) {
                    // Name lookups would go into the tunnel and only time out.
                    markWifiLamps(phoneIp, found)
                    return found.values.toList()
                }
                probeHosts(found.keys.toList(), found)
            } else {
                probeHosts(hosts, found)
                Thread.sleep(400)
                rememberNeighbors(phoneIp, prefix, scanPrefix, found)
                val missing = hosts.filter { found[it] == null }
                if (missing.isNotEmpty()) {
                    probeHosts(missing, found)
                    Thread.sleep(400)
                    rememberNeighbors(phoneIp, prefix, scanPrefix, found)
                }
            }
            discoverNamedHosts(phoneIp, found)
            rememberNeighbors(phoneIp, prefix, scanPrefix, found)
            val names = Executors.newFixedThreadPool(16)
            val nameJobs = found.keys.map { ip ->
                names.submit {
                    val previous = found[ip]?.get("name").orEmpty()
                    if (previous.isNotBlank()) return@submit
                    val name = queryNetbiosName(ip)
                    if (name.isNotBlank()) {
                        found[ip]?.set("name", name)
                    }
                }
            }
            nameJobs.forEach { runCatching { it.get(1, TimeUnit.SECONDS) } }
            names.shutdownNow()
            if (BuildConfig.FULL_LAN_SCAN) markWifiLamps(phoneIp, found)
        } catch (error: Exception) {
            Log.w("LedLan", "sweep failed: ${error.message}")
            rememberNeighbors(phoneIp, prefix, scanPrefix, found)
        } finally {
            if (bound) unbindWifiNetwork()
        }
        Log.i("LedLan", "found=${found.size} ${found.keys}")
        return found.values.toList()
    }

    /**
     * Makes the phone resolve every address through the Wi-Fi interface itself.
     *
     * A VPN sends the app's ordinary traffic into its tunnel, where local
     * addresses do not exist. Devices that ignore ping still answer ARP, so they
     * show up in the neighbor table. Returns false when Android refuses it.
     */
    private fun sweepWifiInterface(
        hosts: List<String>,
        phoneIp: String,
        prefix: String,
        prefixLength: Int,
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
    ): Boolean {
        val first = hosts.firstOrNull()?.let(::ipv4Long) ?: return false
        val last = hosts.lastOrNull()?.let(::ipv4Long) ?: return false
        val interfaceName = wifiInterfaceName()
        for (waitMs in longArrayOf(1500, 1200)) {
            val error = ArpLookup.sweep(interfaceName, first, last)
            Log.i("LedLan", "sweep $interfaceName error=$error")
            if (error != 0) return false
            Thread.sleep(waitMs)
            rememberNeighbors(phoneIp, prefix, prefixLength, found)
        }
        return found.isNotEmpty()
    }

    private fun markWifiLamps(
        phoneIp: String,
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
    ) {
        val hosts = found.keys.filter { it != phoneIp }
        if (hosts.isEmpty()) return
        ArpLookup.openPorts(wifiInterfaceName(), hosts.joinToString("\n"), LAMP_PORT, 1200)
            .lineSequence()
            .forEach { ip -> found[ip]?.set("lamp", "1") }
    }

    /** Adds every host that accepts a connection on [port]. */
    private fun findOpenPort(
        hosts: List<String>,
        port: Int,
        boundToWifi: Boolean,
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
        lamp: Boolean = false,
    ) {
        // A process bound to Wi-Fi needs no interface, which older kernels refuse to set.
        val interfaceName = if (boundToWifi) "" else wifiInterfaceName()
        for (part in hosts.chunked(MAX_PORT_CHECKS)) {
            ArpLookup.openPorts(interfaceName, part.joinToString("\n"), port, 1200)
                .lineSequence()
                .filter { it.isNotBlank() }
                .forEach { ip ->
                    rememberHost(found, ip)
                    if (lamp) found[ip]?.set("lamp", "1")
                }
        }
    }

    private fun wifiInterfaceName(): String = wifiNetworkInterface()?.name ?: "wlan0"

    /** True when a VPN covers this app and does not let it use Wi-Fi directly. */
    private fun vpnBlocksWifi(): Boolean {
        val connectivity = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val active = connectivity.activeNetwork ?: return false
        val capabilities = connectivity.getNetworkCapabilities(active) ?: return false
        if (!capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return false
        val wifiNetwork = findWifiNetwork(connectivity) ?: return true
        return try {
            DatagramSocket().use { wifiNetwork.bindSocket(it) }
            false
        } catch (_: Exception) {
            true
        }
    }

    private fun probeHosts(
        hosts: List<String>,
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
        threads: Int = 32,
    ) {
        if (hosts.isEmpty()) return
        val pool = Executors.newFixedThreadPool(threads)
        val jobs = hosts.map { ip ->
            pool.submit {
                val name = touchHost(ip)
                if (name != null) {
                    rememberHost(found, ip, name)
                }
            }
        }
        jobs.forEach { job ->
            runCatching { job.get(12, TimeUnit.SECONDS) }
        }
        pool.shutdownNow()
    }

    private fun scanPrefixLength(prefixLength: Int): Int {
        return if (prefixLength in 16..30) prefixLength else 24
    }

    private fun lanHosts(phoneIp: String, prefix: String, prefixLength: Int): List<String> {
        val prefixBits = scanPrefixLength(prefixLength)
        val phoneValue = ipv4Long(phoneIp)
        if (phoneValue == null) {
            if (prefix.split('.').size != 3) return emptyList()
            return (1..254).map { host -> "$prefix.$host" }
        }
        val mask = if (prefixBits == 0) 0L else (0xffffffffL shl (32 - prefixBits)) and 0xffffffffL
        val network = phoneValue and mask
        val broadcast = network or (mask.inv() and 0xffffffffL)
        val hostCount = (broadcast - network - 1).coerceAtLeast(0)
        val hosts = ArrayList<String>()
        if (hostCount in 1..1024) {
            var value = network + 1
            while (value < broadcast) {
                val ip = ipv4String(value)
                if (ip != phoneIp) hosts.add(ip)
                value++
            }
            return hosts
        }
        val local = phoneIp.split('.')
        if (local.size == 4) {
            val base = "${local[0]}.${local[1]}.${local[2]}"
            for (host in 1..254) {
                val ip = "$base.$host"
                if (ip != phoneIp) hosts.add(ip)
            }
        }
        return hosts
    }

    private fun ipv4Long(ip: String): Long? {
        val parts = ip.split('.')
        if (parts.size != 4) return null
        var value = 0L
        for (part in parts) {
            val octet = part.toIntOrNull() ?: return null
            if (octet !in 0..255) return null
            value = (value shl 8) or octet.toLong()
        }
        return value
    }

    private fun ipv4String(value: Long): String {
        return listOf(
            (value ushr 24) and 0xff,
            (value ushr 16) and 0xff,
            (value ushr 8) and 0xff,
            value and 0xff,
        ).joinToString(".")
    }

    private fun samePrefix(ip: String, phoneIp: String, prefixLength: Int): Boolean {
        val left = ipv4Long(ip) ?: return false
        val right = ipv4Long(phoneIp) ?: return ip.startsWith("${phoneIp.substringBeforeLast('.')}.")
        val bits = scanPrefixLength(prefixLength)
        if (bits == 0) return true
        val mask = if (bits == 32) 0xffffffffL else ((0xffffffffL shl (32 - bits)) and 0xffffffffL)
        return (left and mask) == (right and mask)
    }

    private fun rememberHost(
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
        ip: String,
        name: String = "",
        mac: String = "",
    ) {
        val last = ip.substringAfterLast('.').toIntOrNull() ?: return
        if (last !in 1..254) return
        val previous = found[ip]
        val merged = (previous ?: mutableMapOf("ip" to ip, "mac" to "")).toMutableMap()
        merged["ip"] = ip
        if (mac.isNotBlank() && isUnicastNeighbor(ip, mac)) {
            merged["mac"] = mac
        }
        if (name.isNotBlank() && merged["name"].isNullOrBlank()) {
            merged["name"] = name
        }
        found[ip] = merged
    }

    private fun rememberNeighbors(
        phoneIp: String,
        prefix: String,
        prefixLength: Int,
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
    ) {
        for (entry in readArpTable()) {
            val ip = entry["ip"] ?: continue
            val matches = if (phoneIp.isNotBlank()) {
                samePrefix(ip, phoneIp, prefixLength)
            } else {
                prefix.isNotBlank() && ip.startsWith("$prefix.")
            }
            if (!matches) continue
            val mac = entry["mac"].orEmpty()
            if (!isUnicastNeighbor(ip, mac)) continue
            val previous = found[ip]
            val merged = entry.toMutableMap()
            val previousName = previous?.get("name").orEmpty()
            if (previousName.isNotBlank()) merged["name"] = previousName
            found[ip] = merged
        }
    }

    private fun isUnicastNeighbor(ip: String, mac: String): Boolean {
        if (ip.isBlank() || mac.isBlank() || mac == "00:00:00:00:00:00") return false
        if (mac.equals("ff:ff:ff:ff:ff:ff", ignoreCase = true)) return false
        if (mac.startsWith("01:00:5e", ignoreCase = true) || mac.startsWith("33:33", ignoreCase = true)) {
            return false
        }
        val last = ip.substringAfterLast('.').toIntOrNull() ?: return false
        return last in 1..254
    }

    private fun touchHost(ip: String): String? {
        var alive = false
        var name = ""
        var socket: DatagramSocket? = null
        try {
            socket = lanDatagram()
            val address = InetAddress.getByName(ip)
            socket.send(DatagramPacket(byteArrayOf(0), 1, address, 9))
        } catch (_: Exception) {
            // A failed send still starts ARP for this address.
        } finally {
            socket?.close()
        }
        if (probeTcp(ip, intArrayOf(445, 139, 135, 3389, 22, 80, 443))) {
            alive = true
        }
        try {
            if (InetAddress.getByName(ip).isReachable(400)) {
                alive = true
            }
        } catch (_: Exception) {
            // ICMP is optional. TCP and UDP probes already trigger ARP.
        }
        val llmnr = queryLlmnrName(ip)
        if (llmnr != null) {
            alive = true
            if (llmnr.isNotBlank()) name = llmnr
        }
        val netbios = queryNetbiosName(ip)
        if (netbios.isNotBlank()) {
            alive = true
            if (name.isBlank()) name = netbios
        }
        return if (alive) name else null
    }

    private fun probeTcp(ip: String, ports: IntArray): Boolean {
        for (port in ports) {
            var client: Socket? = null
            try {
                client = Socket()
                client.connect(InetSocketAddress(ip, port), 220)
                return true
            } catch (error: Exception) {
                if (tcpHostUp(error)) return true
            } finally {
                try {
                    client?.close()
                } catch (_: Exception) {
                }
            }
        }
        return false
    }

    private fun tcpHostUp(error: Exception): Boolean {
        if (error is ConnectException) return true
        if (error is SocketException && error !is SocketTimeoutException) {
            val message = error.message.orEmpty()
            return message.contains("refused", ignoreCase = true) ||
                message.contains("ECONNREFUSED", ignoreCase = true)
        }
        val cause = error.cause
        return cause is ConnectException
    }

    private fun lanDatagram(): DatagramSocket {
        val local = readWlanAddress()?.first
        val socket = if (local.isNullOrBlank()) {
            DatagramSocket()
        } else {
            DatagramSocket(InetSocketAddress(local, 0))
        }
        return socket
    }

    private fun lookupLanName(ip: String): String {
        if (ip.isBlank()) return ""
        val netbios = queryNetbiosName(ip)
        if (netbios.isNotBlank()) return netbios
        return try {
            val host = InetAddress.getByName(ip).canonicalHostName.trim()
            if (host.isBlank() || host == ip) "" else host
        } catch (_: Exception) {
            ""
        }
    }

    private fun queryNetbiosName(ip: String): String {
        var socket: DatagramSocket? = null
        return try {
            socket = lanDatagram()
            socket.soTimeout = 350
            val query = netbiosNodeStatusQuery()
            val address = InetAddress.getByName(ip)
            socket.send(DatagramPacket(query, query.size, address, 137))
            val buffer = ByteArray(512)
            val response = DatagramPacket(buffer, buffer.size)
            socket.receive(response)
            parseNetbiosName(response.data, response.length)
        } catch (_: Exception) {
            ""
        } finally {
            socket?.close()
        }
    }

    private fun netbiosNodeStatusQuery(): ByteArray {
        val packet = ByteArray(50)
        packet[0] = 0x4e
        packet[1] = 0x42
        packet[5] = 0x01
        packet[12] = 0x20
        val encoded = "CKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
        for (index in encoded.indices) {
            packet[13 + index] = encoded[index].code.toByte()
        }
        packet[45] = 0x00
        packet[46] = 0x00
        packet[47] = 0x21
        packet[48] = 0x00
        packet[49] = 0x01
        return packet
    }

    private fun parseNetbiosName(data: ByteArray, length: Int): String {
        if (length < 57) return ""
        val nameCount = data[56].toInt() and 0xff
        var offset = 57
        repeat(nameCount) {
            if (offset + 18 > length) return ""
            val raw = String(data, offset, 15, Charsets.US_ASCII).trim()
            val type = data[offset + 15].toInt() and 0xff
            val flags = ((data[offset + 16].toInt() and 0xff) shl 8) or (data[offset + 17].toInt() and 0xff)
            val group = flags and 0x8000 != 0
            if (!group && raw.isNotBlank() && (type == 0x00 || type == 0x20)) {
                return raw
            }
            offset += 18
        }
        return ""
    }

    private fun discoverNamedHosts(
        phoneIp: String,
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
    ) {
        listenMulticast(found, phoneIp, "239.255.255.250", 1900, ssdpSearch(), 900)
        listenMulticast(found, phoneIp, "224.0.0.251", 5353, mdnsServicesQuery(), 900)
        listenMulticast(found, phoneIp, "224.0.0.252", 5355, llmnrProbeQuery(), 700)
        listenBroadcast(found, phoneIp, 137, netbiosNodeStatusQuery(), 700)
    }

    private fun listenMulticast(
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
        phoneIp: String,
        group: String,
        port: Int,
        query: ByteArray,
        waitMs: Int,
    ) {
        var socket: MulticastSocket? = null
        try {
            val local = readWlanAddress()?.first
            socket = if (local.isNullOrBlank()) {
                MulticastSocket(port)
            } else {
                MulticastSocket(null).apply {
                    reuseAddress = true
                    bind(InetSocketAddress(local, port))
                }
            }
            socket.soTimeout = 200
            val wifiInterface = wifiNetworkInterface()
            val groupAddress = InetAddress.getByName(group)
            if (wifiInterface != null) {
                socket.joinGroup(InetSocketAddress(groupAddress, port), wifiInterface)
            } else {
                socket.joinGroup(groupAddress)
            }
            socket.send(DatagramPacket(query, query.size, groupAddress, port))
            collectDatagrams(socket, found, phoneIp, waitMs)
        } catch (error: Exception) {
            Log.w("LedLan", "multicast $group failed: ${error.message}")
        } finally {
            try {
                socket?.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun listenBroadcast(
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
        phoneIp: String,
        port: Int,
        query: ByteArray,
        waitMs: Int,
    ) {
        var socket: DatagramSocket? = null
        try {
            socket = lanDatagram()
            socket.broadcast = true
            socket.soTimeout = 200
            val broadcast = localBroadcastAddress(phoneIp)
            socket.send(DatagramPacket(query, query.size, broadcast, port))
            collectDatagrams(socket, found, phoneIp, waitMs)
        } catch (error: Exception) {
            Log.w("LedLan", "broadcast $port failed: ${error.message}")
        } finally {
            try {
                socket?.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun collectDatagrams(
        socket: DatagramSocket,
        found: ConcurrentHashMap<String, MutableMap<String, String>>,
        phoneIp: String,
        waitMs: Int,
    ) {
        val deadline = System.currentTimeMillis() + waitMs
        val buffer = ByteArray(1500)
        while (System.currentTimeMillis() < deadline) {
            val packet = DatagramPacket(buffer, buffer.size)
            try {
                socket.receive(packet)
            } catch (_: Exception) {
                continue
            }
            val ip = packet.address?.hostAddress ?: continue
            if (ip == phoneIp || !ip.contains('.')) continue
            val name = parseDiscoveryName(packet.data, packet.length)
            rememberHost(found, ip, name)
        }
    }

    private fun parseDiscoveryName(data: ByteArray, length: Int): String {
        val netbios = parseNetbiosName(data, length)
        if (netbios.isNotBlank()) return netbios
        val text = String(data, 0, length, Charsets.US_ASCII)
        val server = Regex("(?im)^SERVER:\\s*(.+)$").find(text)?.groupValues?.getOrNull(1)?.trim()
        if (!server.isNullOrBlank()) return server.take(48)
        return ""
    }

    private fun wifiNetworkInterface(): NetworkInterface? {
        return try {
            val interfaces = NetworkInterface.getNetworkInterfaces() ?: return null
            for (networkInterface in interfaces) {
                val name = networkInterface.name.lowercase()
                if (name.contains("wlan") || name.contains("wifi") || name.contains("eth")) {
                    if (networkInterface.isUp) return networkInterface
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun localBroadcastAddress(phoneIp: String): InetAddress {
        val parts = phoneIp.split('.')
        val broadcast = if (parts.size == 4) {
            "${parts[0]}.${parts[1]}.${parts[2]}.255"
        } else {
            "255.255.255.255"
        }
        return InetAddress.getByName(broadcast)
    }

    private fun ssdpSearch(): ByteArray {
        return (
            "M-SEARCH * HTTP/1.1\r\n" +
                "HOST: 239.255.255.250:1900\r\n" +
                "MAN: \"ssdp:discover\"\r\n" +
                "MX: 1\r\n" +
                "ST: ssdp:all\r\n" +
                "\r\n"
            ).toByteArray(Charsets.US_ASCII)
    }

    private fun mdnsServicesQuery(): ByteArray {
        return dnsQuery("_services._dns-sd._udp.local", unicast = false)
    }

    private fun llmnrProbeQuery(): ByteArray {
        return dnsQuery("wpad", unicast = true, type = 1)
    }

    private fun queryLlmnrName(ip: String): String? {
        var socket: DatagramSocket? = null
        return try {
            socket = lanDatagram()
            socket.soTimeout = 280
            val query = llmnrProbeQuery()
            val address = InetAddress.getByName(ip)
            socket.send(DatagramPacket(query, query.size, address, 5355))
            val buffer = ByteArray(512)
            val response = DatagramPacket(buffer, buffer.size)
            socket.receive(response)
            parseDiscoveryName(response.data, response.length)
        } catch (_: Exception) {
            null
        } finally {
            socket?.close()
        }
    }

    private fun dnsQuery(name: String, unicast: Boolean, type: Int = 12): ByteArray {
        val labels = name.split('.')
        val body = ArrayList<Byte>()
        body.addAll(listOf(0x12, 0x34, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00).map { it.toByte() })
        for (label in labels) {
            val bytes = label.toByteArray(Charsets.US_ASCII)
            body.add(bytes.size.toByte())
            bytes.forEach { body.add(it) }
        }
        body.add(0)
        val qclass = if (unicast) 0x8001 else 0x0001
        body.addAll(listOf((type shr 8), (type and 0xff), (qclass shr 8), (qclass and 0xff)).map { it.toByte() })
        return body.toByteArray()
    }

    private fun acquireMulticastLock() {
        if (multicastLock?.isHeld == true) return
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        multicastLock = wifi.createMulticastLock("nice_led_lamps_discovery").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseMulticastLock() {
        val lock = multicastLock ?: return
        if (lock.isHeld) {
            lock.release()
        }
        multicastLock = null
    }

    private fun requestBatteryExemptionOnce() {
        // Google Play does not allow this prompt for an app like this one.
        if (!BuildConfig.FULL_LAN_SCAN) return
        val prefs = getSharedPreferences("niceledlamps", MODE_PRIVATE)
        if (prefs.getBoolean("asked_battery", false)) return
        val power = getSystemService(POWER_SERVICE) as PowerManager
        if (power.isIgnoringBatteryOptimizations(packageName)) {
            prefs.edit().putBoolean("asked_battery", true).apply()
            return
        }
        prefs.edit().putBoolean("asked_battery", true).apply()
        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
            data = Uri.parse("package:$packageName")
        }
        startActivity(intent)
    }

    companion object {
        const val ENGINE_ID = "niceledlamps"
        private const val LAMP_PORT = 5577

        /** The most addresses `arp_lookup.c` checks in one call. */
        private const val MAX_PORT_CHECKS = 256
        private val VPN_PROBE_PORTS = intArrayOf(80, 443, 445)
    }
}

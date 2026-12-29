import Foundation

enum FleetDemo {
    /// Invented machines in varied states, checked `age` seconds before `now`.
    static func report(now: Date, age: TimeInterval = 40) -> JSONValue {
        func ago(_ seconds: TimeInterval) -> JSONValue {
            .string(now.addingTimeInterval(-seconds).formatted(.iso8601))
        }
        let tailscale: JSONValue = ["state": "on", "version": "1.106.4", "updateAvailable": false]
        let t3: JSONValue = ["state": "running", "version": "0.1.16"]
        return ["available": true, "checked": ago(age), "machines": [
            ["id": "studio-laptop", "name": "studio-laptop", "kind": "laptop", "model": "Fieldbook 14", "os": "Linux 7.0",
             "online": true, "lastSeen": ago(age), "tailscale": tailscale, "ssh": "on", "t3": t3,
             "metrics": ["cpu": 0.14, "memory": 0.61, "disk": 0.48, "uptimeSeconds": 262_920, "temperatureC": 48,
                         "battery": 0.83, "charging": true],
             "services": [["name": "Docker", "state": "on", "detail": "12 containers"]], "issues": []],
            ["id": "workbench", "name": "workbench", "kind": "desktop", "model": "Tower 5", "os": "Linux 7.0",
             "online": true, "lastSeen": ago(age),
             "tailscale": ["state": "on", "version": "1.104.7", "updateAvailable": true], "ssh": "on", "t3": t3,
             "metrics": ["cpu": 0.37, "memory": 0.72, "disk": 0.91, "uptimeSeconds": 1_036_800, "temperatureC": 57],
             "services": [["name": "Docker", "state": "on", "detail": "6 containers"], ["name": "Backup", "state": "off"]],
             "issues": [["level": "warning", "text": "Disk 91% full"], ["level": "warning", "text": "Restart required"]]],
            ["id": "cloud-one", "name": "cloud-one", "kind": "cloud", "model": "4 vCPU, 8 GB", "os": "Debian 13",
             "online": true, "lastSeen": ago(age), "tailscale": tailscale, "ssh": "on",
             "login": ["host": "cloud-one.example.net", "port": 2222, "user": "sam"], "t3": t3,
             "metrics": ["cpu": 0.08, "memory": 0.44, "disk": 0.35, "uptimeSeconds": 5_184_000],
             "services": [["name": "Web server", "state": "on"], ["name": "Database", "state": "on"]], "issues": []],
            ["id": "media-box", "name": "media-box", "kind": "mini", "model": "Mini PC", "os": "Debian 13",
             "online": true, "lastSeen": ago(age), "tailscale": tailscale, "ssh": "on",
             "t3": ["state": "installed", "version": "0.1.15"],
             "metrics": ["cpu": 0.22, "memory": 0.58, "disk": 0.67, "uptimeSeconds": 734_400, "temperatureC": 51],
             "services": [["name": "Media library", "state": "off"]],
             "issues": [["level": "critical", "text": "5 failed units: media-library, photo-sync, nightly-backup, metrics-exporter, mail-relay"]]],
            ["id": "garden-pi", "name": "garden-pi", "kind": "pi", "model": "Single-board computer",
             "online": false, "lastSeen": ago(11_100), "tailscale": ["state": "off"], "ssh": "unknown",
             "t3": ["state": "unknown"], "services": [], "issues": []],
            ["id": "router", "name": "router", "kind": "gateway", "online": true, "lastSeen": ago(age),
             "tailscale": ["state": "unknown"], "ssh": "unknown", "t3": ["state": "missing"], "services": [], "issues": []],
            ["id": "archive", "name": "archive", "kind": "server", "model": "Rack server", "os": "Debian 13",
             "online": true, "lastSeen": ago(age), "tailscale": tailscale, "ssh": "on", "t3": ["state": "missing"],
             "metrics": ["cpu": 0.03, "memory": 0.29, "disk": 0.54, "uptimeSeconds": 9_936_000, "temperatureC": 38],
             "services": [["name": "File sharing", "state": "on", "detail": "4 shares"]], "issues": []],
            ["id": "pocket-phone", "name": "pocket-phone", "kind": "phone", "os": "iOS", "online": false,
             "lastSeen": ago(8_400), "tailscale": ["state": "off"]],
            ["id": "travel-fold", "name": "travel-fold", "kind": "foldable", "os": "Android 16", "online": true, "lastSeen": ago(age)],
        ], "network": [
            "available": true, "checked": ago(age), "internet": ["state": "on", "latencyMs": 12], "clients": ["wifi": 18, "wired": 7],
            "devices": [
                ["id": "north-gateway", "name": "North Gateway", "kind": "gateway", "model": "Gateway 2", "online": true, "uptimeSeconds": 1_123_200],
                ["id": "studio-switch", "name": "Studio Switch", "kind": "switch", "model": "Switch 16", "online": true, "uptimeSeconds": 1_123_200,
                 "uplink": ["via": "North Gateway", "mbps": 2_500, "expectedMbps": 2_500]],
                ["id": "workshop-switch", "name": "Workshop Switch", "kind": "switch", "model": "Switch 8", "online": true, "uptimeSeconds": 439_200,
                 "uplink": ["via": "Studio Switch", "mbps": 1_000, "expectedMbps": 1_000]],
                ["id": "balcony-ap", "name": "Balcony AP", "kind": "accesspoint", "model": "Access Point 6", "online": true, "clients": 3,
                 "uptimeSeconds": 93_600, "uplink": ["via": "Workshop Switch", "mbps": 100, "expectedMbps": 1_000]],
                ["id": "lounge-ap", "name": "Lounge AP", "kind": "accesspoint", "model": "Access Point 7", "online": true, "clients": 11,
                 "uptimeSeconds": 439_200, "uplink": ["via": "Studio Switch", "mbps": 2_500, "expectedMbps": 2_500]],
                ["id": "studio-ap", "name": "Studio AP", "kind": "accesspoint", "model": "Access Point 6", "online": true, "clients": 4,
                 "uptimeSeconds": 439_200, "uplink": ["via": "Studio Switch", "mbps": 1_000, "expectedMbps": 1_000]],
            ],
        ]]
    }
}

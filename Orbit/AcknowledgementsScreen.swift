import SwiftUI

/// The packages Orbit is built with, and their licences.
struct AcknowledgementsScreen: View {
    private struct Package: Identifiable {
        let name: String
        let use: String
        let license: String
        /// Names of text files in Orbit/Acknowledgements.
        let files: [String]

        var id: String { name }
    }

    private static let packages = [
        Package(name: "libghostty-vt", use: "Terminal emulator", license: "MIT", files: ["libghostty-vt"]),
        Package(name: "simdutf", use: "Part of libghostty-vt", license: "MIT", files: ["simdutf"]),
        Package(name: "Highway", use: "Part of libghostty-vt", license: "Apache 2.0 or BSD", files: ["highway"]),
        Package(name: "uucode", use: "Part of libghostty-vt", license: "MIT", files: ["uucode", "hoehrmann-utf-8", "unicode"]),
        Package(name: "Wuffs", use: "Part of libghostty-vt", license: "MIT", files: ["wuffs"]),
        Package(name: "SwiftNIO SSH", use: "SSH connections", license: "Apache 2.0", files: ["apache-2.0"]),
        Package(name: "SwiftNIO", use: "Network connections", license: "Apache 2.0", files: ["swift-nio-notice", "apache-2.0"]),
        Package(name: "Swift Crypto", use: "Keys and encryption", license: "Apache 2.0", files: ["swift-crypto-notice", "apache-2.0"]),
        Package(name: "Swift ASN.1", use: "Part of Swift Crypto", license: "Apache 2.0", files: ["swift-asn1-notice", "apache-2.0"]),
        Package(name: "Swift Atomics", use: "Part of SwiftNIO", license: "Apache 2.0", files: ["apache-2.0-runtime-exception"]),
        Package(name: "Swift Collections", use: "Part of SwiftNIO", license: "Apache 2.0", files: ["apache-2.0-runtime-exception"]),
        Package(name: "Swift System", use: "Part of SwiftNIO", license: "Apache 2.0", files: ["apache-2.0-runtime-exception"]),
    ]

    @Environment(\.orbitTheme) private var theme

    var body: some View {
        OrbitList {
            Section {
                ForEach(Self.packages) { package in
                    NavigationLink {
                        QuietPage(title: package.name, subtitle: package.license) { text(of: package) }
                    } label: {
                        LabeledContent {
                            Text(package.license)
                        } label: {
                            Text(package.name)
                            Text(package.use)
                        }
                    }
                }
            } footer: {
                Text("Orbit is built with these packages. Thank you to the people who make them.")
            }
        }
    }

    private func text(of package: Package) -> some View {
        OrbitList {
            Section {
                ForEach(package.files, id: \.self) { file in
                    Text(Self.text(file))
                        .font(.caption.monospaced())
                        .foregroundStyle(theme.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private static func text(_ file: String) -> String {
        guard let url = Bundle.main.url(forResource: file, withExtension: "txt") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }
}

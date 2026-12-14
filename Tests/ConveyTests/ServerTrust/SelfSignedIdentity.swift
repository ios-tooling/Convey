import Foundation
import Security

/// A self-signed identity (CN "Convey Test Localhost", SAN localhost + 127.0.0.1, P-256, valid to 2126)
/// for an in-process HTTPS server. Like a scanner's own certificate, it fails system trust.
/// Test-only: the key protects nothing outside this test target.
enum SelfSignedIdentity {
	enum ImportError: Error { case undecodable, status(OSStatus), missingIdentity }

	/// Imported to memory only, so running the tests never touches a keychain.
	@available(macOS 15, iOS 18, *)
	static func load() throws -> SecIdentity {
		guard let data = Data(base64Encoded: pkcs12, options: .ignoreUnknownCharacters) else { throw ImportError.undecodable }
		let options = [kSecImportExportPassphrase as String: "convey", kSecImportToMemoryOnly as String: true] as CFDictionary
		var items: CFArray?
		let status = SecPKCS12Import(data as CFData, options, &items)
		guard status == errSecSuccess else { throw ImportError.status(status) }
		guard let item = (items as? [[String: Any]])?.first?[kSecImportItemIdentity as String] else { throw ImportError.missingIdentity }
		return item as! SecIdentity
	}

	@available(macOS 15, iOS 18, *)
	static func certificateData() throws -> Data {
		var certificate: SecCertificate?
		SecIdentityCopyCertificate(try load(), &certificate)
		guard let certificate else { throw ImportError.missingIdentity }
		return SecCertificateCopyData(certificate) as Data
	}

	private static let pkcs12 = """
	MIID0gIBAzCCA5AGCSqGSIb3DQEHAaCCA4EEggN9MIIDeTCCAm8GCSqGSIb3DQEHBqCCAmAwggJcAgEAMIICVQYJKoZIhvcNAQcB
	MBwGCiqGSIb3DQEMAQMwDgQItjh1VoqXvOgCAggAgIICKOalDTa6mrt859oy0jPqlDpvshaWoGTIhZtwN38mdMlYJzd86AfQfQte
	2SiDYDWipZ6Hm8FD41TZnvDqE9qRx2vHeQ952F31MPK6zTCU0wuBb72IhQ4n+Wcdid028LyC08UPgzrqZY+Tp3S/cLeKhO+hPdOl
	s2taf2kmdZ1zOv8+4tdTYLcJTQxXCAdimTZU51xpaNv8Tf2ApMpGL2eK9/+l/VaTUA6JhSkNHoeYYBxVGhd8TNclnxxBag0LMCBD
	UcMs5NHBUs1p+KEC2hUznVZxG2/4ttIluAvjfLiIIUn1aLEfezWDDEg1Y/hmDTJslTlWL+SvfbcRg2sS+QOHr60BZ3tcQTTVaDBV
	BGLyz6Oqn0584EqHSsTDVdFSqkXqqapCCLfJ4mD2Sndzo9RF0xsCsutfZNNzXQD8uROuY061dOi13bZErUzprf/y2DrN2tjB80HH
	1rDzTDtsaMsXlsp2fRrgc/2Fsl9NKNTVtDc0s95qjRsHTl+IvKrv2FWwCbDKDk58YsDvhrh+nykhDpTW2jeEnpRPhlXKQ5HXVef4
	/EJu5kDS77cQkK68zqd69exsrtl33v3DyTopqDt+XbbQcLGmgcdfLaVjxzaVz54tzN/L7JyMoNWmirhhVMD250uQk8NEqN5K53kD
	ercOU9axH/DgqOWhfdNGYpPlnoqDdQhL52e+0FwP6lVhQm1bDZZyMf0GB0JdqThllP1p0N5LNJjXeYKJGjCCAQIGCSqGSIb3DQEH
	AaCB9ASB8TCB7jCB6wYLKoZIhvcNAQwKAQKggbQwgbEwHAYKKoZIhvcNAQwBAzAOBAjWIyLZAFx+1AICCAAEgZDIyxHmhWAg4Hjy
	Ur8i9a4FKMs0glVKWwBIhMLOdvrZqi0onl0MXOrclsQCVmFVhpErgUxq3kkwS6K8uHLkZEWhFlmdCdoyx1ofA3hCyuzKOuQuITLe
	pJWCi2TXzzWn4WlOW0xs5Vjob9jjHPMwaPaL+lDt50H5/r3NA+jIc3EEOEzcAtmXbdclSv0r3nFpcvsxJTAjBgkqhkiG9w0BCRUx
	FgQUbccBWkKriY1clbldMxegIRoYPYQwOTAhMAkGBSsOAwIaBQAEFATveo4bLBMT+puRTMd1/nTNYV7TBBC6/XKCSUvTzqtnJbm1
	kCRCAgIIAA==
	"""
}

# Tangzo Driver App - iOS Build Setup

## Bundle ID
`com.tangzo.driver`

## GitHub Repository
https://github.com/ak4014263-cell/driver-app

## Version
- **Current:** 1.0.8 (Build 34)
- **Platform:** iOS

---

## 🔐 Required GitHub Secrets

Go to: https://github.com/ak4014263-cell/driver-app/settings/secrets/actions

Add these secrets:

| Secret Name | Description |
|------------|-------------|
| `IOS_DISTRIBUTION_CERT_P12` | Base64 of Distribution Certificate (.p12) |
| `IOS_DISTRIBUTION_CERT_PASSWORD` | Password for .p12 file |
| `IOS_PROVISIONING_PROFILE` | Base64 of Provisioning Profile |
| `APP_STORE_CONNECT_API_KEY_ID` | (Optional) API Key ID |
| `APP_STORE_CONNECT_API_ISSUER_ID` | (Optional) Issuer ID |
| `APP_STORE_CONNECT_API_KEY` | (Optional) Base64 of .p8 |

---

## Steps (Same as Customer App)

1. Update Team ID in `.github/workflows/ExportOptions.plist`
2. Create App ID: `com.tangzo.driver`
3. Create Provisioning Profile: "Tangzo Driver Distribution"
4. Convert to Base64 and add to GitHub Secrets
5. Push workflow: `git push origin master`
6. Run workflow on GitHub Actions
7. Download IPA from Artifacts
8. Upload to App Store Connect

**Full instructions:** See Customer app IOS_SETUP.md


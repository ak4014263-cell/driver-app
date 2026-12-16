# GitHub Actions iOS Build - Complete Setup Guide

## ✅ Files Created

GitHub Actions workflows created for all three apps:
- `.github/workflows/ios-customer.yml`
- `.github/workflows/ios-driver.yml`
- `.github/workflows/ios-restaurant.yml`
- `.github/workflows/ExportOptions.plist`

---

## 📋 Prerequisites

### 1. Apple Developer Account ($99/year)
- Sign up at: https://developer.apple.com/programs/
- You need this to create certificates and publish to App Store

### 2. GitHub Repository
- Your code must be on GitHub
- Repository can be private or public

### 3. Bundle Identifiers
Check your app bundle IDs in:
- `customer/ios/Runner.xcodeproj/project.pbxproj`
- `driver/ios/Runner.xcodeproj/project.pbxproj`
- `restaurant/ios/Runner.xcodeproj/project.pbxproj`

Look for: `PRODUCT_BUNDLE_IDENTIFIER`

Typical format:
- Customer: `com.tangzo.customer`
- Driver: `com.tangzo.driver`
- Restaurant: `com.tangzo.restaurant`

---

## 🔐 Step 1: Create Apple Certificates & Profiles

### A. Create Distribution Certificate

1. **On Mac (or use https://appstoreconnect.apple.com/):**
   ```bash
   # Open Keychain Access
   # Menu: Keychain Access > Certificate Assistant > Request a Certificate from a Certificate Authority
   # Save as: CertificateSigningRequest.certSigningRequest
   ```

2. **In Apple Developer Portal:**
   - Go to: https://developer.apple.com/account/resources/certificates/list
   - Click "+" to add new certificate
   - Choose: **Apple Distribution** (for App Store)
   - Upload your CSR file
   - Download certificate: `distribution.cer`

3. **Install certificate on Mac:**
   - Double-click `distribution.cer`
   - Opens in Keychain Access
   - Find certificate, right-click, Export as `.p12` file
   - Set a password (save this!)

4. **Convert to Base64 for GitHub:**
   ```bash
   cat distribution.p12 | base64 > distribution-base64.txt
   ```

### B. Create App IDs

Go to: https://developer.apple.com/account/resources/identifiers/list

Create App ID for each app:
1. Click "+" to register new identifier
2. Choose "App IDs" → "App"
3. Description: `Tangzo Customer` (or Driver/Restaurant)
4. Bundle ID: Explicit, enter your bundle ID (e.g., `com.tangzo.customer`)
5. Capabilities: Enable what you need:
   - Push Notifications
   - Sign in with Apple
   - Associated Domains
   - etc.
6. Click "Continue" and "Register"
7. Repeat for Driver and Restaurant apps

### C. Create Provisioning Profiles

Go to: https://developer.apple.com/account/resources/profiles/list

For each app (Customer, Driver, Restaurant):

1. Click "+" to generate profile
2. Choose: **App Store**
3. Select your App ID (e.g., `Tangzo Customer`)
4. Select your Distribution Certificate
5. Profile Name: `Tangzo Customer Distribution` (or Driver/Restaurant)
6. Click "Generate"
7. Download the `.mobileprovision` file

8. **Convert to Base64:**
   ```bash
   cat TangzoCustomer.mobileprovision | base64 > customer-profile-base64.txt
   cat TangzoDriver.mobileprovision | base64 > driver-profile-base64.txt
   cat TangzoRestaurant.mobileprovision | base64 > restaurant-profile-base64.txt
   ```

### D. App Store Connect API Key (Optional - for auto-upload)

Go to: https://appstoreconnect.apple.com/access/api

1. Click "+" to generate new key
2. Name: `GitHub Actions`
3. Access: **Developer** or **Admin**
4. Click "Generate"
5. **Download immediately** (can't download again!)
6. Save the:
   - Key ID (e.g., `ABC123XYZ`)
   - Issuer ID (UUID format)
   - API Key file (`.p8`)

7. **Convert API Key to Base64:**
   ```bash
   cat AuthKey_ABC123XYZ.p8 | base64 > api-key-base64.txt
   ```

---

## 🔑 Step 2: Add Secrets to GitHub

Go to your GitHub repository:
**Settings → Secrets and variables → Actions → New repository secret**

Add these secrets:

### Required Secrets:

| Secret Name | Value | How to Get |
|------------|-------|-----------|
| `IOS_DISTRIBUTION_CERT_P12` | Base64 of .p12 | From Step 1A, distribution-base64.txt |
| `IOS_DISTRIBUTION_CERT_PASSWORD` | Password | Password you set when exporting .p12 |
| `IOS_CUSTOMER_PROVISIONING_PROFILE` | Base64 of .mobileprovision | From Step 1C, customer-profile-base64.txt |
| `IOS_DRIVER_PROVISIONING_PROFILE` | Base64 of .mobileprovision | From Step 1C, driver-profile-base64.txt |
| `IOS_RESTAURANT_PROVISIONING_PROFILE` | Base64 of .mobileprovision | From Step 1C, restaurant-profile-base64.txt |

### Optional (for auto-upload to TestFlight):

| Secret Name | Value |
|------------|-------|
| `APP_STORE_CONNECT_API_KEY_ID` | Key ID (e.g., ABC123XYZ) |
| `APP_STORE_CONNECT_API_ISSUER_ID` | Issuer ID (UUID) |
| `APP_STORE_CONNECT_API_KEY` | Base64 of .p8 file |

---

## 📝 Step 3: Update Configuration Files

### A. Update ExportOptions.plist

Edit: `.github/workflows/ExportOptions.plist`

Replace `YOUR_TEAM_ID` with your actual Team ID:
- Find at: https://developer.apple.com/account/#/membership
- Or in Xcode: Preferences → Accounts → (Your Account) → View Details

Replace bundle IDs if different:
```xml
<key>com.tangzo.customer</key>
<string>Tangzo Customer Distribution</string>
```

Change to your actual bundle IDs and profile names.

### B. Check Bundle IDs in Apps

Verify bundle IDs match in each app:

**Customer app:**
```bash
grep -A 1 "PRODUCT_BUNDLE_IDENTIFIER" customer/ios/Runner.xcodeproj/project.pbxproj
```

**Driver app:**
```bash
grep -A 1 "PRODUCT_BUNDLE_IDENTIFIER" driver/ios/Runner.xcodeproj/project.pbxproj
```

**Restaurant app:**
```bash
grep -A 1 "PRODUCT_BUNDLE_IDENTIFIER" restaurant/ios/Runner.xcodeproj/project.pbxproj
```

If different from `com.tangzo.*`, update `ExportOptions.plist` accordingly.

---

## 🚀 Step 4: Push to GitHub

```bash
cd "c:\Users\hp\Downloads\foodie-9.1\foodie-9.1"

# Add workflow files
git add .github/

# Add changes from earlier (pubspec version updates, AAB files info, etc.)
git add customer/pubspec.yaml driver/pubspec.yaml restaurant/pubspec.yaml
git add customer/lib/
git add "AAB Files/"
git add "GITHUB_ACTIONS_IOS_SETUP.md"

# Commit
git commit -m "Add GitHub Actions workflows for iOS builds"

# Push to GitHub
git push origin master
```

If you don't have GitHub remote yet:

```bash
# Create new repo on GitHub first, then:
git remote add origin https://github.com/YOUR_USERNAME/tangzo-apps.git
git branch -M main
git push -u origin main
```

---

## ▶️ Step 5: Run the Workflow

### Option A: Manual Trigger (Recommended for first time)

1. Go to your GitHub repo
2. Click **Actions** tab
3. Choose workflow:
   - "iOS Build - Customer App" (or Driver/Restaurant)
4. Click **Run workflow** button
5. Select branch: `master` or `main`
6. Click green **Run workflow**

### Option B: Automatic (on code push)

Workflow runs automatically when you push changes to:
- `customer/` folder → builds Customer app
- `driver/` folder → builds Driver app
- `restaurant/` folder → builds Restaurant app

---

## 📥 Step 6: Download IPA Files

After build completes (15-20 minutes):

1. Go to **Actions** tab
2. Click on the completed workflow run
3. Scroll down to **Artifacts** section
4. Download:
   - `tangzo-customer-ios`
   - `tangzo-driver-ios`
   - `tangzo-restaurant-ios`
5. Extract .zip files to get .ipa files

---

## 📱 Step 7: Upload to App Store

### Option A: Automatic Upload (if API key configured)

If you added App Store Connect API secrets, the workflow automatically uploads to TestFlight after build.

### Option B: Manual Upload with Transporter

1. **Install Transporter** (Mac only):
   - Download from Mac App Store
   - Or use at: https://apps.apple.com/app/transporter/id1450874784

2. **Upload IPA:**
   - Open Transporter app
   - Drag and drop .ipa file
   - Click "Deliver"
   - Wait for upload to complete

### Option C: Manual Upload with xcrun (Mac command line)

```bash
xcrun altool --upload-app \
             --type ios \
             --file tangzo-customer-ios.ipa \
             --username YOUR_APPLE_ID \
             --password YOUR_APP_SPECIFIC_PASSWORD
```

---

## 🧪 Step 8: TestFlight

After upload completes:

1. Go to: https://appstoreconnect.apple.com/
2. Select your app
3. Go to **TestFlight** tab
4. The build appears in "iOS Builds" (may take 5-10 minutes to process)
5. Add testers or submit for external testing
6. Once approved, submit for App Store review

---

## 🐛 Troubleshooting

### Build Fails: "Code signing error"

**Problem:** Certificate or profile issues

**Solution:**
- Verify all secrets are correctly added in GitHub
- Check Team ID in `ExportOptions.plist`
- Ensure profile names match in `ExportOptions.plist`
- Verify certificates haven't expired in Apple Developer Portal

### Build Fails: "Flutter command not found"

**Problem:** Flutter setup issue

**Solution:**
- Usually temporary GitHub Actions issue
- Re-run the workflow
- Or update flutter-version in .yml files

### Build Fails: "Xcode build failed"

**Problem:** App-specific build issue

**Solution:**
- Check the error logs in GitHub Actions
- May need to fix iOS-specific code
- Try building locally on Mac first: `flutter build ios`

### Upload Fails: "Invalid provisioning profile"

**Problem:** Profile doesn't match certificate

**Solution:**
- Regenerate provisioning profiles in Apple Developer Portal
- Ensure profile is for Distribution (not Development)
- Update Base64 secrets in GitHub

### "No such file or directory: Runner.ipa"

**Problem:** IPA export path issue

**Solution:**
- Check Xcode archive step in logs
- Verify export succeeded
- May need to adjust paths in workflow .yml

---

## 💡 Tips

1. **Test with one app first** - Start with Customer app only
2. **Check build logs carefully** - Errors are usually clear
3. **Keep certificates valid** - They expire yearly
4. **Use TestFlight extensively** - Test before App Store release
5. **Monitor build minutes** - GitHub gives 2000 free minutes/month for private repos
6. **Builds take time** - Each iOS build takes 15-20 minutes

---

## 📊 Build Time & Costs

| Item | Time/Cost |
|------|-----------|
| Initial Setup | 2-3 hours (one-time) |
| Each Build | 15-20 minutes |
| GitHub Actions | 2000 minutes/month free (private repo) |
| Apple Developer | $99/year |
| Upload to TestFlight | 5-10 minutes processing |
| App Store Review | 1-3 days |

**Total for 3 apps:** ~45-60 minutes build time per release

---

## 🎯 Quick Reference Commands

```bash
# Check bundle IDs
grep PRODUCT_BUNDLE_IDENTIFIER */ios/Runner.xcodeproj/project.pbxproj

# Convert to Base64 (Mac/Linux)
cat file.p12 | base64 > output.txt

# Convert to Base64 (Windows PowerShell)
[Convert]::ToBase64String([IO.File]::ReadAllBytes("file.p12")) > output.txt

# Git push workflows
git add .github/
git commit -m "Add iOS build workflows"
git push origin master

# Check git remote
git remote -v
```

---

## 📞 Next Steps

1. **Create Apple Developer Account** (if you don't have)
2. **Follow Step 1** to create certificates and profiles
3. **Add secrets to GitHub** (Step 2)
4. **Update ExportOptions.plist** (Step 3)
5. **Push to GitHub** (Step 4)
6. **Run first build** (Step 5)
7. **Download IPA** (Step 6)
8. **Upload to App Store** (Step 7)

**Need Help?**
- Check error logs in GitHub Actions tab
- Review troubleshooting section
- Verify all secrets are correctly added
- Ensure Apple Developer account is active


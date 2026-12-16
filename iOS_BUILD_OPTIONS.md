# iOS Build Options for Tangzo Apps

## ⚠️ Current Limitation
Your system is **Windows 11**, but iOS builds require **macOS with Xcode**.

---

## Option 1: Use Mac Computer (Recommended)

### Requirements:
- Mac computer (MacBook, iMac, Mac Mini, etc.)
- macOS 12.0 or higher
- Xcode 14.0 or higher (free from App Store)
- Apple Developer Account ($99/year)

### Steps on Mac:

1. **Install Xcode:**
   ```bash
   # Install from Mac App Store
   # OR download from: https://developer.apple.com/xcode/
   ```

2. **Install Flutter on Mac:**
   ```bash
   # Download Flutter SDK for macOS
   cd ~/development
   git clone https://github.com/flutter/flutter.git -b stable
   export PATH="$PATH:`pwd`/flutter/bin"
   
   # Verify installation
   flutter doctor
   ```

3. **Copy Project to Mac:**
   - Transfer entire `foodie-9.1` folder to Mac
   - Or use git to clone from your repository

4. **Build IPA files:**
   ```bash
   # Customer App
   cd customer
   flutter build ipa --release
   
   # Driver App
   cd ../driver
   flutter build ipa --release
   
   # Restaurant App
   cd ../restaurant
   flutter build ipa --release
   ```

5. **IPA files will be at:**
   ```
   customer/build/ios/archive/Runner.xcarchive
   driver/build/ios/archive/Runner.xcarchive
   restaurant/build/ios/archive/Runner.xcarchive
   ```

---

## Option 2: Use Cloud Build Service (Easiest - No Mac Needed!)

### A. Codemagic (Recommended)
**Website:** https://codemagic.io/

**Features:**
- ✅ No Mac needed
- ✅ Free tier available (500 build minutes/month)
- ✅ Automatic code signing
- ✅ Direct upload to App Store
- ✅ Flutter-specific platform

**Setup:**
1. Create account on Codemagic
2. Connect your git repository
3. Add Apple Developer credentials
4. Configure build settings
5. Click "Start new build"
6. Download IPA or auto-deploy to TestFlight

**Pricing:**
- Free: 500 minutes/month
- Starter: $29/month (2000 minutes)
- Pro: Custom pricing

### B. GitHub Actions + Fastlane
**Cost:** Free (if using GitHub)

**Setup:**
```yaml
# .github/workflows/ios-build.yml
name: iOS Build
on: [push]
jobs:
  build:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v2
      - uses: subosito/flutter-action@v2
      - run: flutter pub get
      - run: flutter build ipa --release
```

### C. Bitrise
**Website:** https://www.bitrise.io/

**Features:**
- 45 minutes free build time per month
- Good Flutter support
- Easy integration

---

## Option 3: Use Mac Cloud Service (Rent Mac)

### MacStadium
**Website:** https://www.macstadium.com/

**Features:**
- Rent Mac Mini by the hour (~$1-2/hour)
- Remote access via VNC
- Full macOS environment

### MacinCloud
**Website:** https://www.macincloud.com/

**Features:**
- Pay as you go: $1/hour
- Monthly plans: $20-100/month
- Dedicated or shared Mac

**How to Use:**
1. Sign up and rent a Mac
2. Connect via remote desktop
3. Install Xcode and Flutter
4. Transfer project files
5. Build IPA files
6. Download to your Windows machine

---

## Option 4: Ask Someone with Mac

If you know someone with a Mac:
1. Send them the project folder
2. Share the build commands (see Option 1)
3. They build and send you the IPA files

---

## 🎯 My Recommendation: Codemagic

**Why Codemagic?**
- ✅ No Mac needed
- ✅ Easiest setup
- ✅ Free tier sufficient for occasional builds
- ✅ Automatic code signing
- ✅ Direct App Store upload
- ✅ Flutter-first platform (best Flutter support)

---

## 📋 What You Need for iOS Deployment (Any Option)

### 1. Apple Developer Account
- **Cost:** $99/year
- **Sign up:** https://developer.apple.com/programs/
- **Required for:** App Store submission

### 2. App Store Connect
- **Access:** https://appstoreconnect.apple.com/
- **Used for:** App submission, screenshots, descriptions

### 3. Certificates & Profiles
You need:
- **Distribution Certificate** (for App Store)
- **App IDs** (one per app: Customer, Driver, Restaurant)
- **Provisioning Profiles** (for each app)

**How to create:**
- Codemagic can auto-generate these
- OR create manually in Apple Developer portal

### 4. App Information
Prepare for each app:
- App name
- Description (4000 characters max)
- Keywords
- Screenshots (iPhone 6.7", 6.5", 5.5" and iPad 12.9", 11")
- App icon (1024x1024px)
- Privacy policy URL
- Support URL
- Marketing URL (optional)
- Category selection

---

## 🚀 Quick Start with Codemagic (Step by Step)

### Step 1: Prepare Git Repository
```bash
# If not already using git
cd "c:\Users\hp\Downloads\foodie-9.1\foodie-9.1"
git init
git add .
git commit -m "Prepare for iOS build"

# Push to GitHub/GitLab/Bitbucket
git remote add origin <your-repo-url>
git push -u origin main
```

### Step 2: Codemagic Setup
1. Go to https://codemagic.io/signup
2. Sign up with GitHub/GitLab/Bitbucket
3. Click "Add application"
4. Select your repository
5. Choose "Flutter App"
6. Select iOS as target platform

### Step 3: Configure Build
1. Go to "Build configuration"
2. Set build mode: Release
3. Add Apple Developer credentials:
   - Team ID
   - Issuer ID
   - Key ID
   - Private Key (.p8 file)
4. Configure signing:
   - Select automatic code signing
   - Codemagic will generate certificates

### Step 4: Build
1. Click "Start new build"
2. Select "customer" app first
3. Wait for build to complete (~10-15 minutes)
4. Download IPA file
5. Repeat for "driver" and "restaurant" apps

### Step 5: Upload to App Store
Codemagic can auto-upload, or:
1. Download IPA files
2. Use Transporter app (available on Mac)
3. Or use Application Loader

---

## 💡 Tips

1. **Start with one app first** (Customer app) to test the process
2. **Use Codemagic's automatic code signing** to avoid manual certificate management
3. **Keep your Apple Developer credentials secure** - never commit to git
4. **Test on TestFlight** before releasing to App Store
5. **iOS builds take longer** than Android (15-20 minutes vs 5 minutes)

---

## 📞 Need Help?

If you choose Codemagic or cloud build:
- I can guide you through the setup
- Help configure build scripts
- Create codemagic.yaml configuration file

If you have access to Mac:
- I can provide exact commands to run
- Help troubleshoot Xcode issues
- Guide through certificate creation

---

## ⚠️ Important Notes

- **iOS builds CANNOT be done on Windows** - this is Apple's restriction
- **You MUST have Apple Developer account** ($99/year) to publish to App Store
- **Code signing is complex** - cloud services handle this automatically
- **First-time setup takes time** - but subsequent builds are easier
- **TestFlight is recommended** for beta testing before App Store release

---

## Next Steps

1. **Choose your option** (I recommend Codemagic)
2. **Create Apple Developer account** if you don't have one
3. **Let me know which option** you want to proceed with
4. **I'll guide you** through the specific steps for that option


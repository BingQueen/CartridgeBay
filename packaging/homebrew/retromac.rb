cask "retromac" do
  version "0.1.0"
  sha256 :no_check

  url "https://github.com/BingQueen/RetroMac/releases/download/v#{version}/RetroMac-#{version}-macOS.dmg",
      verified: "github.com/BingQueen/RetroMac/"
  name "RetroMac"
  desc "Native macOS retro game library & emulator frontend powered by ES-DE"
  homepage "https://github.com/BingQueen/RetroMac"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :sonoma"

  app "RetroMac.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-cr", "#{appdir}/RetroMac.app"],
                   sudo: false
  end

  zap trash: [
    "~/Library/Application Support/RetroMac",
    "~/Library/Preferences/dev.retromac.app.plist",
    "~/Library/Saved Application State/dev.retromac.app.savedState",
  ]
end

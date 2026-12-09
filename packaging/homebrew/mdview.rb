# Template for Casks/mdview.rb in the tap repo darkmule/homebrew-mdview.
# Replace version and sha256 for each release (the .sha256 file on the release has it).
cask "mdview" do
  version "1.0.0"
  sha256 "REPLACE_WITH_DMG_SHA256"

  url "https://github.com/darkmule/mdview/releases/download/v#{version}/MDView-#{version}.dmg"
  name "MDView"
  desc "Fast, lightweight Markdown viewer"
  homepage "https://github.com/darkmule/mdview"

  depends_on macos: ">= :ventura"

  app "MDView.app"

  zap trash: [
    "~/Library/Preferences/com.markduell.MDView.plist",
    "~/Library/Saved Application State/com.markduell.MDView.savedState",
  ]
end

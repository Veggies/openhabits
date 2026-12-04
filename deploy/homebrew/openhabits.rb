# Homebrew cask for the OpenHabits Mac app. Lives in the tap
# github.com/Veggies/homebrew-openhabits as Casks/openhabits.rb, so:
#   brew install --cask veggies/openhabits/openhabits
# For a new version, run tool/release_mac.sh --upload and update version
# and sha256 here and in the tap.
cask "openhabits" do
  version "0.4.0"
  sha256 "b002b72fb9fd5306f9b7edc5440f1bb0ed1f44c46a015bf75fe37f7752fa98ff"

  url "https://github.com/Veggies/openhabits/releases/download/v#{version}/OpenHabits-#{version}-macOS.zip"
  name "OpenHabits"
  desc "Habit tracker built around small steps, synced with your own server"
  homepage "https://github.com/Veggies/openhabits"

  livecheck do
    url :url
    strategy :github_releases
  end

  # The app updates itself with Sparkle now, but copies from before 0.5.0
  # can't, so `brew upgrade` keeps updating it too. Once nobody's on those,
  # `auto_updates true` can go here so Homebrew leaves it to the app.
  depends_on macos: :tahoe

  app "OpenHabits.app"
  # `openhabits summary` and the other commands, for scripts and agents.
  binary "#{appdir}/OpenHabits.app/Contents/MacOS/OpenHabits", target: "openhabits"

  zap trash: "~/Library/Containers/com.ryanruddock.openhabits"
end

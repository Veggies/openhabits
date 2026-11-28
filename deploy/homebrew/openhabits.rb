# Homebrew cask for the OpenHabits Mac app. Lives in the tap
# github.com/Veggies/homebrew-openhabits as Casks/openhabits.rb, so:
#   brew install --cask veggies/openhabits/openhabits
# For a new version, run tool/release_mac.sh --upload and update version
# and sha256 here and in the tap.
cask "openhabits" do
  version "0.2.0"
  sha256 "044cbd9b5ec530477c297257b25f52c5f714fdec8ed94f7ffdf7ee3712ab44b3"

  url "https://github.com/Veggies/openhabits/releases/download/v#{version}/OpenHabits-#{version}-macOS.zip"
  name "OpenHabits"
  desc "Habit tracker built around small steps, synced with your own server"
  homepage "https://github.com/Veggies/openhabits"

  livecheck do
    url :url
    strategy :github_releases
  end

  depends_on macos: :tahoe

  app "OpenHabits.app"
  # `openhabits summary` and the other commands, for scripts and agents.
  binary "#{appdir}/OpenHabits.app/Contents/MacOS/OpenHabits", target: "openhabits"

  zap trash: "~/Library/Containers/com.ryanruddock.openhabits"
end

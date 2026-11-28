# Homebrew cask for the OpenHabits Mac app. Lives in the tap
# github.com/Veggies/homebrew-openhabits as Casks/openhabits.rb, so:
#   brew install --cask veggies/openhabits/openhabits
# For a new version, run tool/release_mac.sh --upload and update version
# and sha256 here and in the tap.
cask "openhabits" do
  version "0.2.1"
  sha256 "5c635ba626d0b80e22b3e01521da3d46ae564eee4c1be673fa904cc821cce745"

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

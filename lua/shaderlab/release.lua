-- Server release installed by this plugin version. Hashes come from the GitHub Release assets;
-- update both together.
return {
  version = '0.1.1',
  url = 'https://github.com/ownself/shaderlab-ls/releases/download/v%s/%s',
  sha256 = {
    ['shaderlab-ls-win-x64.exe'] = '87a9259ccb0ad18c4ea59c2af699e05faece0613483638068dfe086525c00794',
    ['shaderlab-ls-linux-x64'] = 'e63fc4ffae67ed11d47d75a32639bade0a8c79004b1b1e3d94184cf3b9d0d923',
    ['shaderlab-ls-osx-arm64'] = '2f35819e39ba4f5e828b72092701382c38d452d25c672c96b893bf376877f14d',
    ['shaderlab-ls-osx-x64'] = '8ecde16d19cb3729d851f88cd215f05825a0b161475e038d63b416415175ce39',
  },
}

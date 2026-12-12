# Import the existing repository. Preserve its URL, display name and
# authentication settings, including any credentials already in Arcane.
resource "arcane_git_repository" "infrastructure" {
  name      = "infrastructure"
  url       = "https://github.com/jnstockley/infrastructure.git"
  auth_type = "none"

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [name, url, auth_type]

    postcondition {
      condition = contains([
        "https://github.com/jnstockley/infrastructure",
        "git@github.com:jnstockley/infrastructure",
        "ssh://git@github.com/jnstockley/infrastructure",
      ], trimsuffix(trimsuffix(self.url, "/"), ".git"))
      error_message = "Import the jnstockley/infrastructure repository from Arcane."
    }
  }
}

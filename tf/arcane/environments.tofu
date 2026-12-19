locals {
  hosts = toset(["photo-server", "racknerd", "synology"])
}

# The manager and agent are already enrolled. Import both environments.
resource "arcane_environment" "host" {
  for_each = local.hosts

  lifecycle {
    prevent_destroy = true

    postcondition {
      condition     = (self.id == "0") == (each.key == "photo-server")
      error_message = "Import the local environment as photo-server and the Racknerd agent as racknerd."
    }
  }
}

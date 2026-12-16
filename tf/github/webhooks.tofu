resource "github_repository_webhook" "code_scanning_alert" {
  for_each = toset([
    data.github_repository.poetry.name,
    data.github_repository.api.name,
    data.github_repository.airflow.name,
    data.github_repository.bsn.name,
    data.github_repository.daybetter-ble-client.name,
    data.github_repository.gh-action-starter.name,
    data.github_repository.gh-ssh-action.name,
    data.github_repository.govee_ble_client.name,
    data.github_repository.govee-cloud.name,
    data.github_repository.govee-hassio.name,
    data.github_repository.ha-daybetter-ble-devices.name,
    data.github_repository.ha-govee-ble-devices.name,
    data.github_repository.infrastructure.name,
    data.github_repository.monopolygo-rewards.name,
    data.github_repository.python-starter.name,
    data.github_repository.secret-santa.name,
    data.github_repository.web-scraper.name,
    data.github_repository.youtube-notify.name
  ])

  repository = each.key

  configuration {
    url          = "https://api.jstockley.com/webhook/github/code-scanning"
    content_type = "json"
    secret       = var.github_webhook_secret
  }

  active = true

  events = ["code_scanning_alert"]
}

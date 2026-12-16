# Nomad job specification for the NGINX application built and published by CI.
# Usage: nomad job plan -var="image_tag=<git-sha>" nomad/nginx-app.nomad.hcl

variable "image_tag" {
  type        = string
  description = "Tag of ghcr.io/hardy-ik/devops-intern-final to deploy (the commit SHA pushed by CI, or latest)."
}

job "nginx-app" {
  datacenters = ["dc1"]
  type        = "service"

  # Rolling deployment. A failed deployment is reverted automatically.
  update {
    max_parallel     = 1
    min_healthy_time = "10s"
    healthy_deadline = "2m"
    auto_revert      = true
  }

  group "web" {
    count = 1

    # Give the service check time to drain from Consul before the task stops.
    shutdown_delay = "5s"

    # Dynamic host port. Nomad picks a free port and maps it to container port 8080.
    network {
      port "http" {
        to = 8080
      }
    }

    service {
      name     = "nginx-app"
      provider = "consul"
      port     = "http"

      check {
        name     = "nginx-app-http"
        type     = "http"
        path     = "/healthz"
        interval = "10s"
        timeout  = "2s"

        check_restart {
          limit = 3
          grace = "30s"
        }
      }
    }

    task "nginx" {
      driver = "docker"

      config {
        image = "ghcr.io/hardy-ik/devops-intern-final:${var.image_tag}"
        ports = ["http"]
      }

      resources {
        cpu    = 100
        memory = 64
      }

      restart {
        attempts = 3
        interval = "30m"
        delay    = "15s"
        mode     = "fail"
      }
    }

    reschedule {
      attempts = 2
      interval = "1h"
      delay    = "30s"
      unlimited = false
    }
  }
}

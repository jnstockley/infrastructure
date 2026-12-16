#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 ]]; then
    echo "Usage: $0 {host|dependencies|misconfig|secrets} REPORT_DIRECTORY" >&2
    exit 2
fi

scope=$1
report_dir=$2

umask 077
workdir=$(mktemp -d "$report_dir/.trivy-groups.XXXXXX")
trap 'rm -rf -- "$workdir"' EXIT

# Keep hashing the exact keys used by the prior publishers.
fingerprint_groups() {
    local key group hash
    while IFS= read -r -d '' key && IFS= read -r -d '' group; do
        hash=$(printf '%s' "$key" | sha256sum)
        printf '{"hash":"%s","group":%s}\n' "${hash%% *}" "$group"
    done
}

group_vulnerabilities() {
    local binary_dir="$report_dir/trivy-opentofu"
    local first second output
    case "$scope" in
        host)
            first="$report_dir/trivy-photo-server.json"
            second="$report_dir/trivy-racknerd.json"
            output="$report_dir/trivy-host-vulnerabilities.sarif"
            ;;
        dependencies)
            first="$report_dir/trivy-dependency-files.json"
            second="$report_dir/trivy-opentofu-binaries.json"
            output="$report_dir/trivy-repository-dependencies.sarif"
            ;;
    esac

    touch "$workdir/providers"
    if [[ "$scope" == dependencies ]]; then
        find -H "$binary_dir" -path '*/providers/*' ! -path '*/modules/*' \
            -name 'terraform-provider-*' \( -type f -o -type l \) -print0 >"$workdir/providers"
    fi

    jq -nj --arg scope "$scope" --arg binary_dir "$binary_dir/" \
        --slurpfile first "$first" --slurpfile second "$second" --rawfile providers "$workdir/providers" '
      def nonempty_string: type == "string" and length > 0;

      def inventory($reports; $label):
        if ($reports | length) == 1 and $reports[0].SchemaVersion == 2 and ($reports[0].Results | type) == "array"
        then $reports[0]
        else error("Invalid Trivy inventory for \($label)")
        end;

      def occurrences($component; $file):
        .Type as $type
        | (.Vulnerabilities // [] | if type == "array" then .[] else error("Invalid vulnerability inventory") end)
        | if ([$type, .VulnerabilityID, .PkgName, .InstalledVersion, .FixedVersion] | all(nonempty_string))
            and (.Severity == "HIGH" or .Severity == "CRITICAL")
          then .
          else error("Incomplete or out-of-scope vulnerability record for \($component)")
          end
        | . as $advisory
        | if $scope == "host" then
            ([(.PkgIdentifier.PURL // "") | capture("[?&]arch=(?<arch>[^&#]+)") | .arch][0]) as $arch
            | {
                key: [$type, .PkgName, .VulnerabilityID],
                advisory: $advisory,
                instance: {text: "\($component): \(.PkgName)\(if $arch then " (\($arch))" else "" end) \(.InstalledVersion); fixed in \(.FixedVersion)"}
              }
          else
            ([(.PkgIdentifier.PURL // "") | match("^pkg:[^/?#]+/[^@?#]+") | .string][0]
              // "\($type)/\(.PkgName)") as $identity
            | {
                key: [$identity, .VulnerabilityID],
                advisory: $advisory,
                instance: {text: "\($component): \(.InstalledVersion); fixed in \(.FixedVersion)", file: $file}
              }
          end;

      def host_occurrences($reports; $host):
        inventory($reports; $host)
        | if .Metadata.OS.Family != "debian" or
            ([.Results[] | select(.Class == "os-pkgs") | .Packages[]?] | length) == 0
          then error("No valid Debian package inventory received from \($host)")
          else .Results[] | select(.Class == "os-pkgs") | occurrences($host; null)
          end;

      def repository_occurrences:
        inventory($first; "repository dependency files") as $dependencies
        | inventory($second; "OpenTofu binaries") as $binaries
        | ($providers | split("\u0000") | map(select(length > 0) | ltrimstr($binary_dir))) as $artifacts
        | if ($artifacts | length) == 0 then error("No OpenTofu providers were downloaded") else . end
        | if any($dependencies.Results[]; .Target == "uv.lock" and (.Packages | length) > 0)
          then ($dependencies.Results[] | occurrences(.Target; .Target))
          else error("Trivy did not inventory uv.lock")
          end,
          (
            ($binaries.Results | map(select(.Type == "gobinary")) | INDEX(.Target)) as $binary_index
            | ("tofu", $artifacts[]) as $artifact
            | $binary_index[$artifact] as $result
            | if ($result.Packages | length) == 0 then error("Trivy did not inventory \($artifact)") else . end
            | ($artifact | split("/")) as $path
            | if $artifact == "tofu" then
                $result | occurrences("OpenTofu CLI"; "tf/.opentofu-version")
              else
                $result | occurrences(
                  "\($path[0]), \($path[2:5] | join("/")) \($path[5])";
                  "tf/\($path[0])/.terraform.lock.hcl"
                )
              end
          );

      [if $scope == "host"
        then host_occurrences($first; "photo-server"), host_occurrences($second; "racknerd")
        else repository_occurrences
       end]
      | group_by(.key)
      | if length > 5000 then error("Vulnerability findings exceed the GitHub SARIF result limit") else . end
      | .[]
      | {
          key: .[0].key,
          advisory: (map(.advisory | select(.Severity == "CRITICAL"))[0] // .[0].advisory),
          instances: (map(.instance) | unique_by(.text))
        }
      | (.key | tojson), "\u0000", tojson, "\u0000"
    ' | fingerprint_groups >"$workdir/groups.jsonl"

    jq -s --arg scope "$scope" '
      def uri: split("/") | map(@uri) | join("/");
      def escape_link: gsub("\\["; "\\[") | gsub("\\]"; "\\]");

      (if $scope == "host" then "Trivy host vulnerabilities" else "Trivy repository dependencies" end) as $tool
      | (if $scope == "host" then "trivy/host-vulnerabilities.yaml" else "trivy/repository-dependencies.yaml" end) as $anchor
      | to_entries
      | map(
          .key as $index
          | .value
          | .group.advisory as $vulnerability
          | "\($vulnerability.VulnerabilityID) in \($vulnerability.PkgName)" as $title
          | (if $scope == "host"
            then "\($vulnerability.VulnerabilityID)/\($vulnerability.PkgName)/\(.hash[:12])"
            else "\($vulnerability.VulnerabilityID)/\(.hash[:16])"
            end) as $id
          | .group.instances as $instances
          | ($instances | map(.text) | join("\n")) as $details
          | {
              rule: ({
                id: $id,
                shortDescription: {text: $title},
                fullDescription: {text: (($vulnerability.Description // $vulnerability.Title // $title)[:1024])},
                properties: {
                  tags: (["security", "vulnerability"] + if $scope == "host" then ["host"] else [] end),
                  "security-severity": (if $vulnerability.Severity == "CRITICAL" then "9.5" else "8.0" end)
                }
              }
              + (if $vulnerability.Description then {help: {text: $vulnerability.Description}} else {} end)
              + (if $vulnerability.PrimaryURL then {helpUri: $vulnerability.PrimaryURL} else {} end)),
              result: ({
                ruleId: $id,
                ruleIndex: $index,
                level: "error",
                locations: [{physicalLocation: {artifactLocation: {uri: $anchor}, region: {startLine: 1}}}],
                partialFingerprints: {primaryLocationLineHash: "\(.hash[:16]):1"}
              } + if $scope == "host" then {
                message: {text: "\($title) (\($vulnerability.Severity))\n\nAffected installations\n\($details)"}
              } else {
                message: {
                  text: "\($title)\n\n\($details)",
                  markdown: "\($title)\n\n\($instances | to_entries | map("- [\(.value.text | escape_link)](\(.key + 1))") | join("\n"))"
                },
                relatedLocations: ($instances | to_entries | map({
                  id: (.key + 1),
                  message: {text: .value.text},
                  physicalLocation: {artifactLocation: {uri: (.value.file | uri)}}
                }))
              } end)
            }
        )
      | {
          "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
          version: "2.1.0",
          runs: [{
            tool: {driver: {name: $tool, rules: map(.rule)}},
            results: map(.result)
          }]
        }
    ' "$workdir/groups.jsonl" >"$workdir/report.sarif"
    mv -f -- "$workdir/report.sarif" "$output"
}

group_misconfigurations() {
    local report="$report_dir/trivy-repository-misconfig.sarif"
    jq -j '
        def escape_link: gsub("\\["; "\\[") | gsub("\\]"; "\\]");
        def source_location:
            {artifactLocation: {uri: .artifactLocation.uri}, region};
        if .version != "2.1.0" or (.runs | length) != 1 or (.runs[0].results | type) != "array"
        then error("Expected one Trivy SARIF run with a results array")
        else .runs[0]
        end
        | .tool.driver.rules as $rules
        | .results | group_by(.ruleId)
        | if length > 5000 then error("Misconfiguration rules exceed the GitHub SARIF result limit") else . end
        | .[]
        | .[0] as $result
        | $rules[$result.ruleIndex] as $rule
        | if $rule.id != $result.ruleId or ($rule.shortDescription.text | type) != "string"
          then error("Invalid Trivy SARIF rule reference")
          else .
          end
        | [
            .[] as $detection
            | $detection.locations[]
            | {
                physicalLocation: (.physicalLocation | source_location),
                message: $detection.message
              }
          ] | group_by(.physicalLocation) | map(last)
        | to_entries
        | map(.value + {id: (.key + 1)}) as $locations
        | ($locations | map({
            id,
            path: "\(.physicalLocation.artifactLocation.uri):\(.physicalLocation.region.startLine)"
          })) as $paths
        | $rule.shortDescription.text as $title
        | $result.ruleId, "\u0000", ({
            ruleId: $result.ruleId,
            ruleIndex: $result.ruleIndex,
            level: $result.level,
            message: {
                text: "\($title)\n\n\($paths | map(.path) | join("\n"))",
                markdown: "\($title)\n\n\($paths | map("- [\(.path | escape_link)](\(.id))") | join("\n"))"
            },
            locations: [{
                physicalLocation: {
                    artifactLocation: {uri: "trivy/repository-misconfig.yaml"},
                    region: {startLine: 1}
                }
            }],
            relatedLocations: $locations
          } | tojson), "\u0000"
    ' "$report" | fingerprint_groups >"$workdir/groups.jsonl"

    jq --slurpfile groups "$workdir/groups.jsonl" '
        .runs[0].results = ($groups | map(.group + {
            partialFingerprints: {primaryLocationLineHash: "\(.hash[:16]):1"}
        }))
        | del(.runs[0].originalUriBaseIds)
    ' "$report" >"$workdir/report.sarif"
    mv -f -- "$workdir/report.sarif" "$report"
}

deduplicate_secrets() {
    local report="$report_dir/trivy-repository-secrets.sarif"
    jq '
        if .version != "2.1.0" or (.runs | length) != 1 or (.runs[0].results | type) != "array"
        then error("Expected one Trivy SARIF run with a results array")
        else .
        end
        | .runs[0].results |= (to_entries | unique_by(.value) | sort_by(.key) | map(.value))
        | if (.runs[0].results | length) > 5000
          then error("Secret findings exceed the GitHub SARIF result limit")
          else .
          end
    ' "$report" >"$workdir/report.sarif"
    mv -f -- "$workdir/report.sarif" "$report"
}

case "$scope" in
    host | dependencies) group_vulnerabilities ;;
    misconfig) group_misconfigurations ;;
    secrets) deduplicate_secrets ;;
    *)
        echo "Unsupported Trivy report scope: $scope" >&2
        exit 2
        ;;
esac

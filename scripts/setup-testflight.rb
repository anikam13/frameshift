# Run in a private macOS Terminal with /usr/bin/ruby. No files are written.
require "base64"
require "io/console"
require "json"
require "open3"
require "openssl"

REPO = "anikam13/frameshift"
ENVIRONMENT = "testflight"
API = "repos/#{REPO}/environments/#{ENVIRONMENT}"
BRANCH = "fix/reference-scan"

def gh(*args, input: "")
  out, _, status = Open3.capture3({"GH_HOST" => "github.com", "GH_DEBUG" => nil},
                                  "gh", *args, stdin_data: input)
  abort "GitHub request failed. Check gh auth status and the testflight environment." unless status.success?
  out
end

def check_environment
  env = JSON.parse(gh("api", API))
  reviewed = env.fetch("protection_rules").any? { |rule| rule["type"] == "required_reviewers" }
  abort "Configure required deployment reviewers first." unless reviewed
  policies = JSON.parse(gh("api", "#{API}/deployment-branch-policies"))
  policy = policies.fetch("branch_policies").first
  unless env.dig("deployment_branch_policy", "custom_branch_policies") &&
         policies["total_count"] == 1 && policy["type"] == "branch" && policy["name"] == BRANCH
    abort "Restrict testflight to the #{BRANCH} branch before adding secrets."
  end
end

def ask(label)
  print "#{label} > "
  STDIN.gets.to_s.strip
end

def credentials(p8, issuer, p12, password)
  id = File.basename(p8)[/\AAuthKey_([A-Z0-9]{10})\.p8\z/, 1]
  abort "Use Apple's original AuthKey_KEYID.p8 filename." unless id
  abort "Invalid team issuer ID." unless issuer.match?(/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/i)
  abort "A password-protected .p12 is required." if password.empty?
  key = File.binread(p8)
  abort "Expected a team API private key." unless key.start_with?("-----BEGIN PRIVATE KEY-----") &&
    OpenSSL::PKey::EC.new(key).private?
  data = File.binread(p12)
  identity = OpenSSL::PKCS12.new(data, password)
  cert = identity.certificate
  abort "Export the distribution identity with its private key." unless cert && identity.key &&
    cert.check_private_key(identity.key)
  subject = cert.subject.to_a.map { |field, value, _| [field, value] }.to_h
  unless subject["OU"] == "23D2L2P29Q" && subject["CN"].to_s.start_with?("Apple Distribution:") &&
         Time.now.between?(cert.not_before, cert.not_after)
    abort "Expected a current Apple Distribution certificate for 23D2L2P29Q."
  end
  {"ASC_KEY_ID" => id, "ASC_ISSUER_ID" => issuer, "ASC_PRIVATE_KEY" => key,
   "DISTRIBUTION_P12" => Base64.strict_encode64(data), "P12_PASSWORD" => password}
rescue OpenSSL::OpenSSLError, SystemCallError, ArgumentError
  abort "Could not validate the Apple key, certificate or password. Check both file paths and formats."
end

if __FILE__ == $PROGRAM_NAME
  abort "Use a private interactive Terminal." unless STDIN.tty? && IO.console
  check_environment
  existing = JSON.parse(gh("secret", "list", "-R", REPO, "-e", ENVIRONMENT, "--json", "name"))
  names = existing.map { |entry| entry.fetch("name") }
  p8 = ask("Full path to AuthKey_KEYID.p8")
  issuer = ask("Issuer ID")
  p12 = ask("Full path to distribution .p12")
  password = IO.console.getpass("Export password (hidden) > ")
  values = credentials(File.expand_path(p8), issuer, File.expand_path(p12), password)
  replacing = names & values.keys
  puts "Will replace #{replacing.join(', ')}." unless replacing.empty?
  abort "Cancelled." unless ask("Type SET to store five secrets in github.com/#{REPO} / #{ENVIRONMENT}") == "SET"
  check_environment
  values.each do |name, value|
    gh("secret", "set", name, "-R", REPO, "-e", ENVIRONMENT, input: value)
    puts "Stored #{name}"
  end
end

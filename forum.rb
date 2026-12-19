require "net/http"
require "json"

class Forum
  ROOT = URI(ENV.fetch("FORUM", "http://127.0.0.1:3063"))
  TYPE = "application/vnd.api+json"
  class Error < StandardError; end

  def initialize(cookies)
    @cookies = cookies
  end

  def snapshot
    @snapshot ||= fetch("/api/sessions/current").dig("data", "attributes")
  end

  def write(path, method, type = nil, attributes = {})
    request = Net::HTTP.const_get(method).new("/api/#{path}")
    request["X-CSRF-Token"] = snapshot.fetch("csrfToken")
    if type
      request["Content-Type"] = TYPE
      request.body = JSON.generate(data: { type:, attributes: })
    end
    perform(request)
  end

  def fetch(path, query = {})
    path += "?" + URI.encode_www_form(query) unless query.empty?
    perform(Net::HTTP::Get.new(path))
  end

  def optional(path)
    fetch(path)
  rescue Error
    nil
  end

  private

  def perform(req)
    if req.path.start_with?("/api/")
      req["Accept"] = TYPE
      req["Api-Version"] = "2026-08-31"
    else
      req["Accept"] = "application/json"
    end
    req["X-Requested-With"] = "XMLHttpRequest"
    req["Cookie"] = @cookies.map { |k, v| "#{k}=#{v}" }.join("; ")
    res = Net::HTTP.start(ROOT.host, ROOT.port, use_ssl: ROOT.scheme == "https",
                          open_timeout: 4, read_timeout: 25) { |http| http.request(req) }
    Array(res.get_fields("set-cookie")).each do |line|
      key, value = line.split(";").first.split("=", 2)
      value.to_s.empty? ? @cookies.delete(key) : @cookies[key] = value
    end
    body = res.body.to_s.empty? ? {} : JSON.parse(res.body)
    unless res.is_a?(Net::HTTPSuccess)
      error = Array(body["errors"]).first
      detail = error.is_a?(Hash) ? error["detail"] || error["title"] : error
      raise Error, detail || body["error"] || "Discourse returned HTTP #{res.code}."
    end
    body
  rescue JSON::ParserError, Timeout::Error, IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError
    raise Error, "Discourse is unavailable. Check the forum connection and try again."
  end
end

require "sinatra/base"
require "rack/session/cookie"
require "securerandom"
require "sanitize"
require "time"
require_relative "forum"

class Bulletin < Sinatra::Base
  use Rack::Session::Cookie, key: "bulletin", secrets: [ENV.fetch("SESSION_SECRET") { SecureRandom.hex(64) }],
      httponly: true, same_site: :lax, secure: ENV["RACK_ENV"] == "production"
  set :show_exceptions, false
  ONLINE = {}
  LOCK = Mutex.new

  helpers do
    def h(value) = Rack::Utils.escape_html(value.to_s)
    def date(value) = Time.iso8601(value).utc.strftime("%m-%d-%Y, %I:%M %p")
    def number(n) = n.to_i.to_s.reverse.scan(/.{1,3}/).join(",").reverse
    def csrf = %(<input type="hidden" name="token" value="#{h session[:token]}">)
    def unpack(row) = row.fetch("attributes").merge("id" => row.fetch("id"))
    def folder(fresh) = %(<span role="img" aria-label="#{fresh ? 'New posts' : 'Read'}" class="folder #{'read' unless fresh}"></span>)
    def fresh?(t) = session[:read][t["id"]].to_s < t["bumpedAt"].to_s
    def thread_path = "/thread/#{@id}"
    def profile(name)
      @profiles ||= {}
      @profiles[name] ||= begin
        path = "/u/#{URI.encode_www_form_component(name)}"
        user = @forum.optional("#{path}.json")&.dig("user") || {}
        unless user.empty?
          user["post_count"] ||= @forum.optional("#{path}/summary.json")&.dig("user_summary", "post_count")
        end
        user
      end
    end

    def cooked(html)
      doc = Nokogiri::HTML5.fragment(html)
      doc.css("img[src], a[href]").each do |node|
        key = node.name == "img" ? "src" : "href"
        node[key] = URI.join(Forum::ROOT, node[key]).to_s if node[key].start_with?("/")
      rescue URI::Error
        node.remove_attribute(key)
      end
      Sanitize.fragment(doc.to_html, Sanitize::Config::BASIC.merge(
        elements: Sanitize::Config::BASIC[:elements] + %w[img aside h1 h2 h3 h4],
        attributes: {"img" => %w[src alt], "a" => %w[href title]},
        protocols: {"img" => {"src" => %w[http https]}, "a" => {"href" => %w[http https mailto]}}
      ))
    end

    def page(path, query = {})
      @page = [params[:page].to_i, 1].max
      %w[before after].each { |k| query["page[#{k}]"] = params[k] if params[k] }
      doc = @forum.fetch(path, query.merge("page[size]" => 10))
      @pages = {}
      {"prev" => -1, "next" => 1}.each do |rel, delta|
        link = doc.dig("links", rel)
        next unless link && @page + delta > 0
        cursor = Rack::Utils.parse_nested_query(URI(link).query).fetch("page").slice("before", "after")
        @pages[rel] = "?" + URI.encode_www_form(cursor.merge(page: @page + delta))
      end
      doc.fetch("data").map { |row| unpack(row) }
    end

    def finish(path)
      if request.env["HTTP_HX_REQUEST"]
        headers "HX-Redirect" => path
        halt 200, ""
      end
      redirect path, 303
    end
  end

  get "/htmx.js" do
    send_file File.join(__dir__, "node_modules/htmx.org/dist/htmx.min.js")
  end

  before do
    next if request.path == "/htmx.js"
    headers "Cache-Control" => "private, no-store",
            "Content-Security-Policy" => "default-src 'self'; img-src http: https:; style-src 'self' 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'"
    session[:token] ||= SecureRandom.hex(24)
    halt 403, "Invalid form token" if request.post? && !Rack::Utils.secure_compare(session[:token], params[:token].to_s)
    session[:read] ||= {}
    @forum = Forum.new(session[:cookies] ||= {})
    @site = @forum.snapshot
    @user = @site["currentUser"]
    @categories = @site["categories"].to_h { |c| [c["id"], c] }
    @online = LOCK.synchronize do
      ONLINE.delete_if { |_, (seen, _)| seen < Time.now - 900 }
      ONLINE[session.id.to_s] = [Time.now, @user&.fetch("username")]
      ONLINE.values.map(&:last)
    end
    @notice = session.delete(:notice)
    halt erb(:login) if @site["loginRequired"] && !@user && request.get?
  end

  error Forum::Error do
    @error = env["sinatra.error"].message
    status request.env["HTTP_HX_REQUEST"] ? 200 : 422
    erb :error
  end

  get "/" do
    @topics = @forum.fetch("/api/topic-summaries", "page[size]" => 50)["data"].map { |r| unpack(r) }
    @stats = @forum.optional("/about.json")&.dig("about", "stats")
    erb :index
  end

  get %r{/forum/(\d+)|/latest} do |id|
    @category = @categories.fetch(id.to_i) { halt 404 } if id
    @title = @category ? @category["name"] : "Latest Threads"
    @topics = page("/api/topic-summaries", id ? {"filter[categoryId]" => id} : {})
    erb :list
  end

  get "/search" do
    @title = "Search"
    @query = params[:q].to_s.strip
    @results = @forum.fetch("/search.json", q: @query)["topics"] unless @query.empty?
    erb :search
  end

  get %r{/thread/(\d+)} do |id|
    @id = id
    @topic = unpack(@forum.fetch("/api/discussions/#{id}")["data"])
    @title = @topic["title"]
    @category = @categories[@topic["categoryId"]]
    @posts = page("/api/discussions/#{id}/posts")
    session[:read].delete(id)
    session[:read][id] = Time.now.utc.iso8601(6) unless @pages["next"]
    session[:read].shift while session[:read].size > 24
    erb :thread
  end

  get "/new" do
    @title = "Post New Thread"
    @category = @categories[params[:forum].to_i]
    erb :new
  end

  get("/login") { erb :login }

  post "/login" do
    @forum.write("sessions", :Post, "sessions", login: params[:login], password: params[:password])
    session[:token] = SecureRandom.hex(24)
    finish "/"
  end

  post "/logout" do
    @forum.write("sessions/current", :Delete)
    LOCK.synchronize { ONLINE.delete(session.id.to_s) }
    session.clear
    finish "/"
  end

  post "/new" do
    doc = @forum.write("discussions", :Post, "discussions", categoryId: params[:forum].to_i,
                       title: params[:title], raw: params[:raw], typingDurationMsecs: params[:elapsed].to_i)
    session[:notice] = "Pending moderator approval." unless doc["data"]
    finish doc["data"] ? "/thread/#{doc['data']['id']}" : "/"
  end

  post %r{/thread/(\d+)/reply} do |id|
    quotes = Array(params[:quotes]).map(&:to_i).uniq.take(10).map do |post_id|
      p = unpack(@forum.fetch("/api/discussion-posts/#{post_id}")["data"])
      halt 400 unless p["topicId"] == id.to_i
      text = Nokogiri::HTML5.fragment(p["cooked"]).text.strip
      %([quote="#{p['username']}, post:#{p['postNumber']}, topic:#{id}"]\n#{text}\n[/quote]\n\n)
    end
    attrs = {topicId: id.to_i, typingDurationMsecs: params[:elapsed].to_i, raw: quotes.join + params[:raw].to_s}
    doc = @forum.write("discussion-posts", :Post, "discussion-posts", attrs)
    session[:notice] = doc["data"] ? "Your reply was posted." : "Pending moderator approval."
    finish "/thread/#{id}" + (params[:location].to_s[/\A\?[\w%=&-]+\z/] || "")
  end

  post %r{/thread/(\d+)/like/(\d+)} do |id, post_id|
    @forum.write("discussion-posts/#{post_id}/like", params[:liked] == "true" ? :Delete : :Post)
    @post = unpack(@forum.fetch("/api/discussion-posts/#{post_id}")["data"])
    @id = id
    return erb(:like, layout: false) if request.env["HTTP_HX_TARGET"] == "like-#{post_id}"
    redirect "/thread/#{id}#post#{@post['postNumber']}", 303
  end

  run! if app_file == $PROGRAM_NAME
end

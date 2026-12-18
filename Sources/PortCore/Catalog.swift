/// What Portside knows about common servers: how to recognise them, how risky they are when
/// reachable from the network, and how to make them listen on this Mac only.
public enum Catalog {
    struct Framework {
        let label: String
        /// Matched against the process's argument words (path components, lowercased).
        let words: [String]
        let fix: String
        var risk: Risk = .warning
        var why = "Anyone on this network can open it. Dev servers often expose source maps, debug pages and config."
    }

    /// Checked in order, so more specific entries come first.
    static let frameworks: [Framework] = [
        Framework(label: "Next.js", words: ["next", "next-server", "next-router-worker"],
                  fix: "Start it with `next dev -H 127.0.0.1`."),
        Framework(label: "Vite", words: ["vite"],
                  fix: "Drop `--host`, or remove `server.host` from vite.config, so it listens on localhost only."),
        Framework(label: "Astro", words: ["astro"],
                  fix: "Drop `--host`, or remove `server.host` from astro.config."),
        Framework(label: "SvelteKit", words: ["svelte-kit"],
                  fix: "Drop `--host` from the dev command."),
        Framework(label: "Nuxt", words: ["nuxt", "nuxi"],
                  fix: "Start it with `--host 127.0.0.1`."),
        Framework(label: "Remix", words: ["remix"],
                  fix: "Drop `--host` from the dev command."),
        Framework(label: "Storybook", words: ["storybook", "start-storybook"],
                  fix: "Start it with `--host 127.0.0.1`."),
        Framework(label: "webpack", words: ["webpack", "webpack-dev-server"],
                  fix: "Set `devServer.host` to `127.0.0.1`."),
        Framework(label: "Create React App", words: ["react-scripts"],
                  fix: "Set `HOST=127.0.0.1` before `npm start`."),
        Framework(label: "Parcel", words: ["parcel"],
                  fix: "Start it with `--host 127.0.0.1`."),
        Framework(label: "Expo", words: ["expo"],
                  fix: "A phone needs the LAN to reach Expo. When testing in a simulator only, start it with `--localhost`."),
        Framework(label: "Wrangler", words: ["wrangler"],
                  fix: "Start it with `--ip 127.0.0.1`."),
        Framework(label: "Jupyter", words: ["jupyter", "jupyter-lab", "jupyter-notebook", "jupyter-server", "ipykernel_launcher"],
                  fix: "Start it with `--ip=127.0.0.1`, or set `c.ServerApp.ip = \"127.0.0.1\"`.",
                  risk: .high,
                  why: "Jupyter runs code. Anyone on this network who gets past its token can run commands as you."),
        Framework(label: "Streamlit", words: ["streamlit"],
                  fix: "Start it with `--server.address 127.0.0.1`."),
        Framework(label: "Gradio", words: ["gradio"],
                  fix: "Call `launch(server_name=\"127.0.0.1\")`."),
        Framework(label: "Uvicorn", words: ["uvicorn"],
                  fix: "Start it with `--host 127.0.0.1` (the default) instead of `0.0.0.0`."),
        Framework(label: "Gunicorn", words: ["gunicorn"],
                  fix: "Bind with `-b 127.0.0.1:PORT`."),
        Framework(label: "Hypercorn", words: ["hypercorn"],
                  fix: "Bind with `--bind 127.0.0.1:PORT`."),
        Framework(label: "Django", words: ["runserver", "django-admin"],
                  fix: "Start it with `runserver 127.0.0.1:8000`."),
        Framework(label: "Flask", words: ["flask"],
                  fix: "Drop `--host=0.0.0.0` from `flask run`."),
        Framework(label: "http.server", words: ["http.server", "simplehttpserver"],
                  fix: "Start it with `python3 -m http.server --bind 127.0.0.1`.",
                  why: "Anyone on this network can browse and download every file in the folder it serves."),
        Framework(label: "MkDocs", words: ["mkdocs"],
                  fix: "Serve with `-a 127.0.0.1:8000`."),
        Framework(label: "Rails", words: ["rails"],
                  fix: "Start it with `bin/rails server -b 127.0.0.1`."),
        Framework(label: "Puma", words: ["puma"],
                  fix: "Bind with `-b tcp://127.0.0.1:PORT`."),
        Framework(label: "Jekyll", words: ["jekyll"],
                  fix: "Drop `--host 0.0.0.0` from `jekyll serve`."),
        Framework(label: "Hugo", words: ["hugo"],
                  fix: "Drop `--bind 0.0.0.0` from `hugo server`."),
        Framework(label: "Phoenix", words: ["phx.server"],
                  fix: "Set `http: [ip: {127, 0, 0, 1}]` in config/dev.exs."),
        Framework(label: "PHP server", words: ["artisan"],
                  fix: "Start it with `--host=127.0.0.1`."),
        Framework(label: "nodemon", words: ["nodemon"],
                  fix: "Make the server it restarts listen on `127.0.0.1`."),
    ]

    struct Service {
        let label: String
        let names: [String]
        let risk: Risk
        let why: String
        let fix: String
    }

    /// Known servers by process name. `risk` applies when they are reachable from the network.
    static let services: [Service] = [
        Service(label: "Redis", names: ["redis-server"], risk: .high,
                why: "Redis has no password by default, so anyone on this network can read and write it.",
                fix: "Set `bind 127.0.0.1 -::1` and `protected-mode yes` in redis.conf."),
        Service(label: "Memcached", names: ["memcached"], risk: .high,
                why: "Memcached has no authentication, so anyone on this network can read and write it.",
                fix: "Start it with `-l 127.0.0.1`."),
        Service(label: "MongoDB", names: ["mongod"], risk: .high,
                why: "MongoDB runs without access control unless it was turned on.",
                fix: "Set `net.bindIp: 127.0.0.1` in mongod.conf."),
        Service(label: "Elasticsearch", names: ["elasticsearch"], risk: .high,
                why: "A development Elasticsearch often has security turned off.",
                fix: "Set `network.host: 127.0.0.1` in elasticsearch.yml."),
        Service(label: "Ollama", names: ["ollama"], risk: .high,
                why: "Ollama has no authentication, so anyone on this network can run, pull and delete your models.",
                fix: "Unset `OLLAMA_HOST`, or set it to `127.0.0.1:11434`, then restart Ollama."),
        Service(label: "LM Studio", names: ["lms", "lm studio"], risk: .high,
                why: "The LM Studio server has no authentication by default.",
                fix: "Turn off \"Serve on Local Network\" in the server settings."),
        Service(label: "Docker API", names: ["dockerd"], risk: .high,
                why: "An open Docker API gives full control of the machine.",
                fix: "Do not expose the Docker daemon over TCP."),
        Service(label: "PostgreSQL", names: ["postgres", "postmaster"], risk: .warning,
                why: "PostgreSQL is reachable from this network. pg_hba.conf decides who gets in.",
                fix: "Set `listen_addresses = 'localhost'` in postgresql.conf."),
        Service(label: "MySQL", names: ["mysqld", "mariadbd"], risk: .warning,
                why: "MySQL is reachable from this network, and development installs often have a blank root password.",
                fix: "Set `bind-address = 127.0.0.1` in my.cnf."),
        Service(label: "RabbitMQ", names: ["beam.smp"], risk: .warning,
                why: "An Erlang node is reachable from this network.",
                fix: "Bind the listeners to `127.0.0.1` in its configuration."),
        Service(label: "MinIO", names: ["minio"], risk: .warning,
                why: "MinIO is reachable from this network, often with default credentials in development.",
                fix: "Start it with `--address 127.0.0.1:9000`."),
        Service(label: "AnyDesk", names: ["anydesk"], risk: .warning,
                why: "AnyDesk accepts direct connections from this network, which skips its relay servers.",
                fix: "If you do not need direct connections, turn off \"Enable direct connections\" in AnyDesk's Security settings."),
        Service(label: "TeamViewer", names: ["teamviewer", "teamviewer_service", "teamviewer_desktop"], risk: .warning,
                why: "TeamViewer accepts connections from this network.",
                fix: "Turn off incoming LAN connections in TeamViewer's options if you do not use them."),
        Service(label: "RustDesk", names: ["rustdesk"], risk: .warning,
                why: "RustDesk accepts direct connections from this network.",
                fix: "Turn off direct IP access in RustDesk's security settings if you do not use it."),
        Service(label: "VNC server", names: ["vncserver", "x11vnc", "tigervnc"], risk: .high,
                why: "A VNC server gives screen and keyboard control to whoever gets in.",
                fix: "Bind it to `127.0.0.1` and reach it through an SSH tunnel."),
        Service(label: "nginx", names: ["nginx"], risk: .notice,
                why: "nginx is serving to this network.",
                fix: "Use `listen 127.0.0.1:PORT;` in its server blocks."),
        Service(label: "Caddy", names: ["caddy"], risk: .notice,
                why: "Caddy is serving to this network.",
                fix: "Add `bind 127.0.0.1` to the site block."),
        Service(label: "Apache", names: ["httpd"], risk: .notice,
                why: "Apache is serving to this network.",
                fix: "Use `Listen 127.0.0.1:PORT` in httpd.conf."),
    ]

    /// macOS processes worth naming, with where to switch them off.
    static let apple: [String: (label: String, note: String)] = [
        "ControlCenter": ("AirPlay Receiver",
                          "Turn off AirPlay Receiver in System Settings, General, AirDrop & Handoff, if you do not use it."),
        "rapportd": ("Handoff and Continuity",
                     "Needed for Handoff, Universal Clipboard and Sidecar. Turn off Handoff in System Settings, General, AirDrop & Handoff, if you do not use them."),
        "sharingd": ("Sharing", "Needed for AirDrop. Set AirDrop to Contacts Only or Receiving Off in Control Center when on a public network."),
        "screensharingd": ("Screen Sharing", "Turn it off in System Settings, General, Sharing, if you do not use it."),
        "sshd": ("Remote Login (SSH)", "Turn off Remote Login in System Settings, General, Sharing, if you do not use it."),
        "smbd": ("File Sharing", "Turn off File Sharing in System Settings, General, Sharing, if you do not use it."),
        "cupsd": ("Printer Sharing", "Turn off Printer Sharing in System Settings, General, Sharing, if you do not use it."),
        "remoted": ("Remote device service", "Nothing to do: macOS uses it to talk to paired devices."),
        "mDNSResponder": ("Bonjour", "Nothing to do: it advertises this Mac's shared services on the network."),
    ]

    /// Labels that serve web pages, so "Open in browser" makes sense.
    public static let httpLabels: Set<String> = Set(frameworks.map(\.label))
        .union(["nginx", "Caddy", "Apache", "Ollama", "LM Studio", "MinIO", "Elasticsearch"])

    /// Interpreters and runtimes that dev servers run on.
    static let runtimes: Set<String> = [
        "node", "bun", "deno", "python", "python3", "ruby", "php", "java", "dotnet", "beam.smp",
        "perl", "go", "cargo", "air", "uvicorn", "gunicorn", "hypercorn", "flask", "rails", "puma",
        "hugo", "jekyll", "streamlit", "jupyter", "jupyter-lab", "next-server",
    ]

    static func service(named name: String) -> Service? {
        let lower = name.lowercased()
        return services.first { service in service.names.contains { lower == $0 || lower.hasPrefix($0 + ":") } }
    }

    /// The argument words of a command line: every path component of every argument, lowercased.
    static func words(_ arguments: [String]) -> [String] {
        var out: [String] = []
        for argument in arguments.prefix(24) {
            let lower = argument.lowercased()
            if lower.hasPrefix("-") && !lower.contains("=") { continue }
            for part in lower.split(whereSeparator: { $0 == "/" || $0 == " " || $0 == "=" }) {
                var word = String(part)
                for suffix in [".js", ".mjs", ".cjs", ".ts", ".py", ".rb", ".exe"] where word.hasSuffix(suffix) {
                    word.removeLast(suffix.count)
                }
                if !word.isEmpty { out.append(word) }
            }
        }
        return out
    }

    static func framework(for arguments: [String]) -> Framework? {
        let found = Set(words(arguments))
        // `python -m http.server` keeps the module name as its own word.
        return frameworks.first { framework in framework.words.contains { found.contains($0) } }
    }

    /// The name of the .app bundle an executable lives in, if any.
    public static func appName(for path: String?) -> String? {
        guard let path, let range = path.range(of: ".app/", options: .caseInsensitive) else { return nil }
        let bundle = path[..<range.lowerBound]
        guard let slash = bundle.lastIndex(of: "/") else { return String(bundle) }
        return String(bundle[bundle.index(after: slash)...])
    }

    static func isSystemPath(_ path: String?) -> Bool {
        guard let path else { return false }
        return ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/usr/bin/", "/Library/Apple/"]
            .contains { path.hasPrefix($0) }
    }
}

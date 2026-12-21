# server_lite.jl — stdlib-only HTTP API server for the multi-iso orchestrator.
#
# This is the RUNNABLE sibling of `server.jl`. `server.jl` needs
# HTTP.jl + JSON.jl, whose pkgimages cannot compile in this container's
# Julia (see the env note in labs/prd-perf-bridges.md), so that server can
# never boot here or in CI and the orchestrator's live path could never be
# exercised. This server implements the SAME HTTP API on the stdlib only
# (`Sockets` + `jsonlite.jl` + a hand-rolled HTTP/1.1 handler), so the
# sidecar boots anywhere Julia boots and `MultiIsoService` has something
# real to talk to.
#
# Usage:
#     julia --startup-file=no --project=. server_lite.jl [--port 8090]
#
# Endpoints (identical to server.jl):
#     POST /register     Register an entity
#     POST /unregister   Remove an entity
#     POST /batch_register    Register a JSON array of entities in ONE request
#     POST /batch_unregister  Remove a JSON array of ids in ONE request
#     GET  /spatial/:v   Entities at icosahedral vertex v
#     GET  /faction/:f   Entities in faction f
#     GET  /social/:s    Entities in social group s
#     POST /intersect    Multi-axis intersection
#     POST /batch_query  Many axis queries in ONE request -> {"results":[[...],...]}
#     GET  /stats        Orchestrator statistics
#     GET  /health       Health check
#
# Wire: `include("orchestrator.jl")` (module MultiIso, stdlib-only) +
# `include("jsonlite.jl")` (module JsonLite, stdlib-only). No registered
# packages -- see README.md.

include("orchestrator.jl")
include("jsonlite.jl")

using .MultiIso
using .JsonLite
using Sockets
using UUIDs

const ORCH = MultiIso.Orchestrator()

# ---- handlers (return (status, body_dict)) -----------------------------

function handle(method::String, target::String, rawbody::Vector{UInt8})
    if target == "/health"
        return (200, Dict{String,Any}("status" => "ok",
                                      "entities" => length(ORCH.entities)))
    end

    if target == "/stats"
        axes = Dict{String,Any}(string(k) => length(v) for (k, v) in ORCH.by_axis)
        return (200, Dict{String,Any}("total_entities" => length(ORCH.entities),
                                      "axes" => axes))
    end

    if target == "/register" && method == "POST"
        data = JsonLite.parse_json(String(rawbody))
        data isa AbstractDict || return (400, Dict{String,Any}("error" => "bad body"))
        entity = MultiIso.Entity(;
            id             = get(data, "id", string(UUIDs.uuid4())),
            facility       = get(data, "facility", 1),
            spatial_vertex = get(data, "spatial_vertex", 0),
            faction_id     = get(data, "faction_id", 0),
            birth_year     = get(data, "birth_year", 2026),
            social_group   = get(data, "social_group", 0),
            game_class     = get(data, "game_class", 0),
            chunk_key      = get(data, "chunk_key", -1))
        MultiIso.register!(ORCH, entity)
        return (200, Dict{String,Any}("id" => entity.id, "nsc9" => entity.nsc9[:spatial]))
    end

    if target == "/unregister" && method == "POST"
        data = JsonLite.parse_json(String(rawbody))
        data isa AbstractDict || return (400, Dict{String,Any}("error" => "bad body"))
        id = string(get(data, "id", ""))
        removed = MultiIso.unregister!(ORCH, id)
        return (200, Dict{String,Any}("id" => id, "removed" => removed))
    end

    if target == "/batch_register" && method == "POST"
        data = JsonLite.parse_json(String(rawbody))
        data isa AbstractVector || return (400, Dict{String,Any}("error" => "body must be a JSON array"))
        n = 0
        for d in data
            d isa AbstractDict || continue
            entity = MultiIso.Entity(;
                id             = get(d, "id", string(UUIDs.uuid4())),
                facility       = get(d, "facility", 1),
                spatial_vertex = get(d, "spatial_vertex", 0),
                faction_id     = get(d, "faction_id", 0),
                birth_year     = get(d, "birth_year", 2026),
                social_group   = get(d, "social_group", 0),
                game_class     = get(d, "game_class", 0),
                chunk_key      = get(d, "chunk_key", -1))
            MultiIso.register!(ORCH, entity)
            n += 1
        end
        return (200, Dict{String,Any}("registered" => n, "entities" => length(ORCH.entities)))
    end

    if target == "/batch_unregister" && method == "POST"
        data = JsonLite.parse_json(String(rawbody))
        data isa AbstractVector || return (400, Dict{String,Any}("error" => "body must be a JSON array"))
        n = 0
        for d in data
            id = d isa AbstractDict ? string(get(d, "id", "")) : string(d)
            if id == ""
                continue
            end
            if MultiIso.unregister!(ORCH, id)
                n += 1
            end
        end
        return (200, Dict{String,Any}("removed" => n, "entities" => length(ORCH.entities)))
    end

    m = match(r"^/spatial/(\d+)$", target)
    if !isnothing(m)
        v = parse(Int, m.captures[1])
        return (200, Dict{String,Any}("vertex" => v,
                                      "entity_ids" => collect(MultiIso.spatial_at(ORCH, v))))
    end

    m = match(r"^/faction/(\d+)$", target)
    if !isnothing(m)
        f = parse(Int, m.captures[1])
        return (200, Dict{String,Any}("faction_id" => f,
                                      "entity_ids" => collect(MultiIso.faction_eq(ORCH, f))))
    end

    m = match(r"^/social/(\d+)$", target)
    if !isnothing(m)
        s = parse(Int, m.captures[1])
        return (200, Dict{String,Any}("social_group" => s,
                                      "entity_ids" => collect(MultiIso.social_eq(ORCH, s))))
    end

    m = match(r"^/chunk/(\d+)$", target)
    if !isnothing(m)
        c = parse(Int, m.captures[1])
        return (200, Dict{String,Any}("chunk_key" => c,
                                      "entity_ids" => collect(MultiIso.chunk_at(ORCH, c))))
    end

    if target == "/intersect" && method == "POST"
        data = JsonLite.parse_json(String(rawbody))
        data isa AbstractDict || return (400, Dict{String,Any}("error" => "bad body"))
        kwargs = Dict{Symbol,Any}()
        haskey(data, "spatial_vertex") && (kwargs[:spatial] = MultiIso.spatial_at(ORCH, data["spatial_vertex"]))
        haskey(data, "faction_id")     && (kwargs[:faction] = MultiIso.faction_eq(ORCH, data["faction_id"]))
        haskey(data, "social_group")   && (kwargs[:social]  = MultiIso.social_eq(ORCH, data["social_group"]))
        haskey(data, "chunk_key")      && (kwargs[:chunk]   = MultiIso.chunk_at(ORCH, data["chunk_key"]))
        ids = MultiIso.intersect(ORCH; kwargs...)
        ents = [Dict{String,Any}(
            "id" => e.id, "facility" => e.facility,
            "spatial_vertex" => e.spatial_vertex, "faction_id" => e.faction_id,
            "birth_year" => e.birth_year, "social_group" => e.social_group,
            "game_class" => e.game_class, "chunk_key" => e.chunk_key) for e in MultiIso.query(ORCH; kwargs...)]
        return (200, Dict{String,Any}("count" => length(ids),
                                      "entity_ids" => collect(ids),
                                      "entities" => ents))
    end

    if target == "/batch_query" && method == "POST"
        data = JsonLite.parse_json(String(rawbody))
        data isa AbstractDict || return (400, Dict{String,Any}("error" => "bad body"))
        specs = get(data, "queries", Any[])
        specs isa AbstractVector || return (400, Dict{String,Any}("error" => "queries must be an array"))
        results = Any[]
        for spec in specs
            if !(spec isa AbstractDict)
                push!(results, Any[]); continue
            end
            kind = string(get(spec, "kind", "chunk"))
            ids = if kind == "chunk"
                MultiIso.chunk_at(ORCH, get(spec, "key", -1))
            elseif kind == "spatial"
                MultiIso.spatial_at(ORCH, get(spec, "v", 0))
            elseif kind == "faction"
                MultiIso.faction_eq(ORCH, get(spec, "f", 0))
            elseif kind == "social"
                MultiIso.social_eq(ORCH, get(spec, "s", 0))
            elseif kind == "intersect"
                kw = Dict{Symbol,Any}()
                haskey(spec, "spatial") && (kw[:spatial] = MultiIso.spatial_at(ORCH, spec["spatial"]))
                haskey(spec, "faction") && (kw[:faction] = MultiIso.faction_eq(ORCH, spec["faction"]))
                haskey(spec, "social")  && (kw[:social]  = MultiIso.social_eq(ORCH, spec["social"]))
                haskey(spec, "chunk")   && (kw[:chunk]   = MultiIso.chunk_at(ORCH, spec["chunk"]))
                MultiIso.intersect(ORCH; kw...)
            else
                Any[]
            end
            push!(results, collect(ids))
        end
        return (200, Dict{String,Any}("results" => results))
    end

    return (404, Dict{String,Any}("error" => "Not found: $target"))
end

# ---- minimal HTTP/1.1 request loop -------------------------------------

function read_request(sock)
    # Read headers up to the blank line, then Content-Length bytes of body.
    header = IOBuffer()
    while true
        line = readline(sock; keep = true)
        if line == ""                       # EOF / client hung up
            return nothing
        end
        if line == "\r\n" || line == "\n"   # end of headers
            break
        end
        print(header, line)
    end
    text = String(take!(header))
    lines = split(text, "\r\n")
    isempty(lines) && return nothing
    parts = split(lines[1], " ")
    length(parts) < 3 && return nothing
    method, target = String(parts[1]), String(parts[2])
    len = 0
    for l in lines[2:end]
        lo = lowercase(l)
        if startswith(lo, "content-length:")
            len = parse(Int, strip(l[(length("content-length:") + 1):end]))
        end
    end
    body = UInt8[]
    if len > 0
        body = read(sock, len)
    end
    return (method, target, body)
end

function write_response(sock, status::Int, body::String)
    reason = status == 200 ? "OK" : status == 400 ? "Bad Request" :
             status == 404 ? "Not Found" : "Internal Server Error"
    payload = Vector{UInt8}(codeunits(body))
    resp = "HTTP/1.1 $status $reason\r\n" *
           "Content-Type: application/json\r\n" *
           "Content-Length: $(length(payload))\r\n" *
           "Connection: close\r\n\r\n"
    # ONE write of headers+body: two separate small writes trip Nagle +
    # delayed-ACK (~40 ms each on loopback), so a request cost ~80 ms instead
    # of ~1 ms. A single write keeps the whole response in one segment.
    write(sock, vcat(Vector{UInt8}(codeunits(resp)), payload))
    flush(sock)
end

function main()
    port = 8090
    args = ARGS
    i = 1
    while i <= length(args)
        if args[i] == "--port" && i < length(args)
            port = parse(Int, args[i + 1]); i += 2
        else
            i += 1
        end
    end

    server = listen(ip"0.0.0.0", port)
    println("Multi-iso orchestrator HTTP API (stdlib-only) on port $port")
    flush(stdout)

    while true
        sock = accept(server)
        try
            # Disable Nagle so the single-write response is not held back
            # waiting for an ACK of a previous small segment.
            Sockets.nagle(sock, false)
            req = read_request(sock)
            if req === nothing
                close(sock); continue
            end
            method, target, body = req
            status, data = Base.invokelatest(handle, method, target, body)
            write_response(sock, status, JsonLite.encode(data))
        catch e
            try
                write_response(sock, 500, JsonLite.encode(Dict{String,Any}("error" => string(e))))
            catch
            end
        finally
            close(sock)
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end

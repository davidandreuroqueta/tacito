from __future__ import annotations

RENAMED = {
    "procesar": "process",
    "pendientes": "pending",
    "indexar": "index",
    "buscar": "search",
    "listar": "list",
    "importar": "import",
    "notas": "notes",
    "nombrar": "name-voices",
    "vivo": "live",
    "despues": "after",
    "tarea": "task",
    "correo": "email",
}
RENAMED_SUBCOMMANDS = {"brief": {"dia": "day", "evento": "event"}}
RENAMED_OPTIONS = {
    "process": {"--forzar": "--force"},
    "import": {
        "--titulo": "--title",
        "--proyecto": "--project",
        "--inicio": "--start",
        "--participantes": "--participants",
        "--procesar": "--process",
    },
    "live": {
        "--transcribir": "--transcribe",
        "--tramos": "--segments",
        "--desde": "--since",
        "--modo": "--mode",
        "--pregunta": "--question",
    },
    "task": {"--hecha": "--done"},
    "brief": {
        "--titulo": "--title",
        "--inicio": "--start",
        "--fin": "--end",
        "--participantes": "--participants",
        "--carpeta": "--folder",
        "--indice": "--index",
        "--enviar": "--send",
        "--fecha": "--date",
    },
}
FREE_TEXT_OPTIONS = ("--question", "--title")


def _renamed_option(options: dict[str, str], args: list[str]) -> str | None:
    is_value = False
    for arg in args:
        if not is_value and arg in options:
            return f"unknown option '{arg}' (renamed to '{options[arg]}')"
        is_value = not is_value and arg in FREE_TEXT_OPTIONS
    return None


def renamed_hint(argv: list[str]) -> str | None:
    name, args = argv[0], argv[1:]
    if name in RENAMED:
        return f"unknown command '{name}' (renamed to '{RENAMED[name]}')"
    subcommand = RENAMED_SUBCOMMANDS.get(name, {}).get(args[0]) if args else None
    if subcommand:
        return f"unknown command '{name} {args[0]}' (renamed to '{name} {subcommand}')"
    return _renamed_option(RENAMED_OPTIONS.get(name, {}), args)

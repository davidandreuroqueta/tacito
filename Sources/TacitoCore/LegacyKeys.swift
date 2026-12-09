import Foundation

public enum LegacyKeys {
    public enum Kind: String, CaseIterable, Sendable {
        case meta
        case transcript
        case voices
        case voiceLibrary = "voice_library"
        case notes
        case summary
        case brief
        case liveState = "live_state"
        case liveSegment = "live_segment"
        case liveAnswer = "live_answer"
        case livePanel = "live_panel"
        case liveMention = "live_mention"
        case liveCards = "live_cards"
        case todayAgenda = "today_agenda"
        case config
    }

    public struct Table: Equatable, Sendable {
        public let rename: [String: String]
        public let values: [String: [String: String]]
    }

    public static let table: [Kind: Table] = [
        .meta: Table(
            rename: [
                "titulo": "title",
                "titulo_origen": "title_source",
                "titulo_app": "app_title",
                "inicio": "start",
                "fin": "end",
                "estado": "state",
                "tipo": "kind",
                "participantes": "participants",
                "duracion_s": "duration_s",
                "avisos": "warnings",
                "incidencias": "incidents",
                "micro": "microphone",
                "audio_reunion": "meeting_audio",
                "silencio_insertado_s": "inserted_silence_s",
                "silencio_insertado_s.yo": "me",
                "silencio_insertado_s.otros": "others",
                "notas": "notes",
                "voces": "voices",
                "motor": "engine",
                "turnos": "turns",
                "palabras": "words",
                "transcrita": "transcribed_at",
                "resumida": "summarized_at",
                "reintentos": "retries",
                "proyecto": "project",
                "plantilla": "template",
                "asistentes": "attendees",
                "asistentes[].nombre": "name",
                "evento": "event",
                "evento.titulo": "title",
                "evento.inicio": "start",
                "evento.fin": "end",
                "evento.participantes": "participants",
                "evento.calendario": "calendar",
                "evento.organizador": "organizer",
                "evento.asistentes": "attendees",
                "evento.asistentes[].nombre": "name",
                "pantalla": "screen",
                "pantalla.fichero": "file",
                "pantalla.desfase_s": "offset_s",
                "pantalla.fotogramas": "frames",
                "pantalla.fuente": "source",
                "capturas_auto": "auto_screenshots",
                "capturas_auto[].fichero": "file",
                "capturas_auto[].motivo": "reason",
                "importada": "imported",
                "importada.origen": "source",
                "importada.cuando": "at",
            ],
            values: [
                "titulo_origen": ["calendario": "calendar", "resumen": "summary", "importado": "imported"],
                "estado": [
                    "grabando": "recording", "grabada": "recorded", "transcrita": "transcribed",
                    "resumida": "summarized", "notas": "notes",
                ],
                "tipo": ["reunion": "meeting", "notas": "notes"],
                "plantilla": ["cliente": "client", "interna": "internal", "1a1": "one-on-one", "comite": "committee"],
                "capturas_auto[].motivo": ["nota": "note", "escena": "scene", "periodica": "periodic"],
                "app": ["Notas": "Notes", "Presencial": "In person"],
            ]),
        .transcript: Table(
            rename: [
                "[].a": "start",
                "[].b": "end",
                "[].quien": "speaker",
                "[].texto": "text",
                "[].voz": "voice",
            ],
            values: [:]),
        .voices: Table(
            rename: [
                "modelo": "model",
                "convocados": "invitees",
                "voces": "voices",
                "voces[].pista": "track",
                "voces[].etiqueta": "label",
                "voces[].nombre": "name",
                "voces[].origen": "source",
                "voces[].similitud": "similarity",
                "voces[].segundos": "seconds",
                "voces[].muestra": "sample",
                "voces[].huella": "embedding",
            ],
            values: [
                "voces[].pista": ["yo": "me", "otros": "others", "sala": "room"],
                "voces[].origen": ["conocida": "known", "calendario": "calendar"],
            ]),
        .voiceLibrary: Table(
            rename: [
                "personas": "people",
                "personas.{}[].huella": "embedding",
                "personas.{}[].reunion": "meeting",
                "personas.{}[].voz": "voice",
                "personas.{}[].segundos": "seconds",
            ],
            values: [:]),
        .notes: Table(
            rename: [
                "parrafos": "paragraphs",
                "parrafos[].texto": "text",
            ],
            values: [:]),
        .summary: Table(
            rename: [
                "plantilla": "template",
                "secciones": "sections",
                "secciones[].titulo": "title",
                "secciones[].puntos": "points",
                "secciones[].puntos[].texto": "text",
                "secciones[].puntos[].autor": "author",
                "secciones[].puntos[].minuto": "at_s",
                "secciones[].puntos[].minute": "at_s",
                "tareas": "tasks",
                "tareas[].texto": "text",
                "tareas[].responsable": "owner",
                "tareas[].fecha": "due",
                "tareas[].minuto": "at_s",
                "tareas[].minute": "at_s",
                "tareas[].hecha": "done",
                "objetivos_sin_tocar": "untouched_goals",
            ],
            values: [
                "plantilla": ["cliente": "client", "interna": "internal", "1a1": "one-on-one", "comite": "committee"],
                "secciones[].puntos[].autor": ["notas": "notes", "ia": "ai"],
            ]),
        .brief: Table(
            rename: [
                "objetivos": "goals",
                "objetivos[].texto": "text",
                "objetivos[].tratado": "covered",
                "ia": "ai",
                "previas": "previous",
                "previas[].carpeta": "folder",
                "previas[].fecha": "date",
                "previas[].titulo": "title",
                "tareas_abiertas": "open_tasks",
                "tareas_abiertas[].texto": "text",
                "tareas_abiertas[].responsable": "owner",
                "tareas_abiertas[].fecha": "date",
                "tareas_abiertas[].titulo": "title",
                "tareas_abiertas[].carpeta": "folder",
                "aviso": "warning",
            ],
            values: [:]),
        .liveState: Table(
            rename: [
                "cubiertos": "covered",
                "actualizado": "updated_at",
                "yo": "me",
                "otros": "others",
            ],
            values: [:]),
        .liveSegment: Table(
            rename: [
                "quien": "speaker",
                "t0": "start",
                "t1": "end",
                "texto": "text",
            ],
            values: [
                "quien": ["Yo": "me", "Otros": "others"]
            ]),
        .liveAnswer: Table(
            rename: [
                "modo": "mode",
                "pregunta": "question",
                "respuesta": "answer",
                "minuto": "at_s",
                "minute": "at_s",
                "hora": "time",
                "cubre_hasta": "covered_until",
                "segundos": "seconds",
            ],
            values: [
                "modo": [
                    "resumen": "summary", "minuto": "minute", "cinco": "five", "preguntas": "questions",
                    "libre": "free",
                ]
            ]),
        .livePanel: Table(
            rename: [
                "decisiones": "decisions",
                "decisiones[].texto": "text",
                "decisiones[].responsable": "owner",
                "decisiones[].minuto": "at_s",
                "decisiones[].minute": "at_s",
                "tareas": "tasks",
                "tareas[].texto": "text",
                "tareas[].responsable": "owner",
                "tareas[].minuto": "at_s",
                "tareas[].minute": "at_s",
                "preguntas": "questions",
                "preguntas[].texto": "text",
                "preguntas[].responsable": "owner",
                "preguntas[].minuto": "at_s",
                "preguntas[].minute": "at_s",
                "cubre_hasta": "covered_until",
            ],
            values: [:]),
        .liveMention: Table(
            rename: [
                "minuto": "at_s",
                "minute": "at_s",
                "texto": "text",
                "motivo": "reason",
            ],
            values: [
                "motivo": ["nombre": "name", "pregunta": "question"]
            ]),
        .liveCards: Table(
            rename: [
                "[].minute": "at_s"
            ],
            values: [:]),
        .todayAgenda: Table(
            rename: [
                "fecha": "date",
                "generado": "generated_at",
                "eventos": "events",
                "eventos[].titulo": "title",
                "eventos[].inicio": "start",
                "eventos[].fin": "end",
                "eventos[].participantes": "participants",
            ],
            values: [:]),
        .config: Table(
            rename: [
                "carpeta": "meetings_dir",
                "apps[].nombre": "name",
                "apps[].navegador": "browser",
                "segundosParaDetectar": "detect_after_s",
                "segundosParaTerminar": "end_after_s",
                "horasMaximas": "max_hours",
                "segundosMinimos": "min_seconds",
                "aviso": "prompt",
                "audioSistema": "system_audio",
                "usarCalendario": "use_calendar",
                "margenCalendarioMin": "calendar_margin_min",
                "calendariosIgnorados": "ignored_calendars",
                "microDeLaReunion": "use_meeting_microphone",
                "yo": "me",
                "otros": "others",
                "sala": "room",
                "idioma": "language",
                "motor": "engine",
                "whisper_cpp.modelos": "models",
                "whisper_cpp.hilos": "threads",
                "mlx_whisper.modelo": "model",
                "parakeet.modelo": "model",
                "elevenlabs.modelo": "model",
                "elevenlabs.secreto": "secret",
                "voces": "voices",
                "voces.activo": "enabled",
                "voces.paquete": "package",
                "voces.modelo": "model",
                "voces.dispositivo": "device",
                "voces.umbral": "threshold",
                "voces.min_segundos_reconocer": "min_seconds_recognize",
                "voces.min_segundos_aprender": "min_seconds_learn",
                "voces.huellas_por_persona": "embeddings_per_person",
                "voces.biblioteca": "library",
                "glosario": "glossary",
                "glosario_extra": "extra_glossary",
                "correcciones": "corrections",
                "resumen": "summary",
                "resumen.activo": "enabled",
                "resumen.modelo": "model",
                "resumen.estructurado": "structured",
                "dominios_internos": "internal_domains",
                "correo": "email",
                "correo.modelo": "model",
                "correo.estilo": "style",
                "correo.mi_email": "my_email",
                "audio.conservar_wav": "keep_wav",
                "pesados": "heavy",
                "pesados.memoria_libre_min": "min_free_memory_pct",
                "vivo": "live",
                "vivo.transcribir_en_segundo_plano": "background_transcription",
                "vivo.modelo": "model",
                "vivo.motor": "engine",
                "vivo.trozo_s": "chunk_s",
                "vivo.solape_s": "overlap_s",
                "vivo.espera_s": "wait_s",
                "vivo.timeout_claude_s": "llm_timeout_s",
                "vivo.tope_s": "budget_s",
                "vivo.reserva_claude_s": "llm_reserve_s",
                "vivo.nombres": "names",
                "secretos": "secrets",
                "secretos.prefijo_keychain": "keychain_service_prefix",
            ],
            values: [
                "aviso": ["notificacion": "notification", "ambos": "both"]
            ]),
    ]
}

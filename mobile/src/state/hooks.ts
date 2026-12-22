import { useSyncExternalStore } from "react";
import type { Meeting } from "@/meetings/meta";
import type { Project } from "@/projects/projects";
import type { SessionState } from "@/recording/session";
import type { Settings } from "@/settings/settings";
import { library, projects, session, settings, summaries } from "@/state/app";
import type { SummaryState } from "@/summary/summaries";
import { onModelChange, modelState, type ModelState } from "@/transcription/download";
import { queue } from "@/transcription/controller";
import type { QueueState } from "@/transcription/queue";

export const useMeetings = (): Meeting[] => useSyncExternalStore(library.subscribe, library.meetings);

export const useDeleted = (): Meeting[] => useSyncExternalStore(library.subscribe, library.deleted);

export const useMeeting = (folder: string): Meeting | undefined =>
  useSyncExternalStore(library.subscribe, () => library.meeting(folder));

export const useProjects = (): Project[] => useSyncExternalStore(projects.subscribe, projects.all);

export const useSettings = (): Settings => useSyncExternalStore(settings.subscribe, settings.current);

export const useModel = (): ModelState => useSyncExternalStore(onModelChange, modelState);

export const useSummaries = (): SummaryState => useSyncExternalStore(summaries.subscribe, summaries.current);

export const useQueue = (): QueueState => useSyncExternalStore(queue.subscribe, queue.current);

export const useSession = <Value extends string | number | boolean | number[]>(
  pick: (state: SessionState) => Value,
): Value => useSyncExternalStore(session.subscribe, () => pick(session.current()));

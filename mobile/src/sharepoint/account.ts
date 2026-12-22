import {
  AuthRequest,
  exchangeCodeAsync,
  makeRedirectUri,
  refreshAsync,
  type TokenResponse,
} from "expo-auth-session";
import Constants from "expo-constants";
import * as SecureStore from "expo-secure-store";
import { asObject, asText } from "@/files/files";

const REFRESH_KEY = "microsoft-refresh-token";
const USER_KEY = "microsoft-user";
const SCOPES = ["openid", "profile", "offline_access", "https://graph.microsoft.com/Files.ReadWrite.All"];
const EARLY_MS = 60_000;
const ONLY_HERE = { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY };

const microsoft = asObject(asObject(Constants.expoConfig?.extra).microsoft);
const clientId = asText(microsoft.clientId);
const authority = `https://login.microsoftonline.com/${asText(microsoft.tenantId) || "organizations"}/oauth2/v2.0`;
const discovery = { authorizationEndpoint: `${authority}/authorize`, tokenEndpoint: `${authority}/token` };

export const canSignIn = clientId !== "";

export class SignedOutError extends Error {}

type Access = { token: string; until: number };

let access: Access | undefined;
let user = canSignIn ? (SecureStore.getItem(USER_KEY) ?? "") : "";
const listeners = new Set<() => void>();

export const signedInAs = (): string => user;

export function onAccountChange(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

function setUser(name: string): void {
  user = name;
  for (const listener of listeners) listener();
}

function nameIn(idToken: string | undefined): string {
  const claims = idToken?.split(".")[1];
  if (!claims) return "";
  const bytes = Uint8Array.from(atob(claims.replace(/-/g, "+").replace(/_/g, "/")), (letter) =>
    letter.charCodeAt(0),
  );
  return asText(asObject(JSON.parse(new TextDecoder().decode(bytes))).preferred_username);
}

async function keep(answer: TokenResponse): Promise<string> {
  access = { token: answer.accessToken, until: Date.now() + (answer.expiresIn ?? 0) * 1000 - EARLY_MS };
  if (answer.refreshToken) await SecureStore.setItemAsync(REFRESH_KEY, answer.refreshToken, ONLY_HERE);
  return answer.accessToken;
}

export async function signIn(): Promise<boolean> {
  const redirectUri = makeRedirectUri({ scheme: "tacito", path: "auth" });
  const request = new AuthRequest({ clientId, redirectUri, scopes: SCOPES, usePKCE: true });
  const result = await request.promptAsync(discovery);
  if (result.type === "error")
    throw new Error(result.error?.description ?? result.error?.message ?? "sign-in failed");
  if (result.type !== "success") return false;
  const answer = await exchangeCodeAsync(
    {
      clientId,
      redirectUri,
      code: result.params.code ?? "",
      extraParams: { code_verifier: request.codeVerifier ?? "" },
    },
    discovery,
  );
  await keep(answer);
  const name = nameIn(answer.idToken);
  await SecureStore.setItemAsync(USER_KEY, name, ONLY_HERE);
  setUser(name);
  return true;
}

export async function accessToken(): Promise<string> {
  if (access && access.until > Date.now()) return access.token;
  const refreshToken = await SecureStore.getItemAsync(REFRESH_KEY);
  if (!refreshToken) throw new SignedOutError("signed out");
  return keep(await refreshAsync({ clientId, refreshToken, scopes: SCOPES }, discovery));
}

export async function signOut(): Promise<void> {
  access = undefined;
  await SecureStore.deleteItemAsync(REFRESH_KEY);
  await SecureStore.deleteItemAsync(USER_KEY);
  setUser("");
}

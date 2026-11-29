// Push registration with the Expo push service. The server stores the device
// (POST /api/push/devices) and sends only fixed, generic text; the lock screen never shows content.
// Notifications carry data.path (a website path) and tapping one opens that screen.
import * as Device from "expo-device";
import * as Notifications from "expo-notifications";
import { Platform } from "react-native";
import { isDemo } from "@/data";
import { registerDevice, unregisterDevice } from "./api";
import { config } from "./config";

export type PushResult = { ok: true } | { ok: false; reason: string };

const native = Platform.OS === "ios" || Platform.OS === "android";

if (native) Notifications.setNotificationHandler({
  handleNotification: async () => ({ shouldShowBanner: true, shouldShowList: true, shouldPlaySound: false, shouldSetBadge: false }),
});

/** Android shows nothing (and asks nothing on Android 13+) until a channel exists. Same id as app.json's defaultChannel. */
async function androidChannel(): Promise<void> {
  if (Platform.OS !== "android") return;
  await Notifications.setNotificationChannelAsync("default", { name: "Forum", importance: Notifications.AndroidImportance.DEFAULT });
}

async function token(): Promise<string | null> {
  if (!native || !Device.isDevice || !config.easProjectId) return null;
  return (await Notifications.getExpoPushTokenAsync({ projectId: config.easProjectId })).data;
}

/** Asks for permission (only when `ask`), then registers this phone for the signed-in member. */
export async function registerForPush(ask: boolean): Promise<PushResult> {
  if (isDemo) return { ok: false, reason: "Demo mode: nothing is registered." };
  if (!native) return { ok: false, reason: "Notifications need the phone app." };
  if (!Device.isDevice) return { ok: false, reason: "Push needs a real phone, not a simulator." };
  if (!config.easProjectId) return { ok: false, reason: "No EAS project id yet (needs the Expo organisation)." };

  await androidChannel();
  let { status } = await Notifications.getPermissionsAsync();
  if (status !== "granted" && ask) status = (await Notifications.requestPermissionsAsync()).status;
  if (status !== "granted") return { ok: false, reason: "Notifications are off. Turn them on in Settings." };

  try {
    const t = await token();
    if (!t) return { ok: false, reason: "No push token." };
    await registerDevice(t, Platform.OS === "android" ? "android" : "ios", `${config.appVersion} (${config.buildNumber})`);
    return { ok: true };
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    // Until Firebase (FCM) is set up for this build, Android cannot get a push token.
    if (Platform.OS === "android" && /firebase|fcm|google/i.test(msg)) return { ok: false, reason: "Notifications aren't set up for Android yet." };
    return { ok: false, reason: msg };
  }
}

/** On sign-out, so a shared phone stops getting this member's pushes. Call before the session ends. */
export async function revokePush(): Promise<void> {
  if (isDemo) return;
  try {
    const t = await token();
    if (t) await unregisterDevice(t);
  } catch {}
}

export async function permissionGranted(): Promise<boolean> {
  if (!native) return false;
  return (await Notifications.getPermissionsAsync()).status === "granted";
}

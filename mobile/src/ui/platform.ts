import { Platform } from "react-native";

const FIRST_WITH_ACCESSORY = 26;

export const IS_IOS = Platform.OS === "ios";
export const HAS_ACCESSORY = Platform.OS === "ios" && parseInt(Platform.Version, 10) >= FIRST_WITH_ACCESSORY;

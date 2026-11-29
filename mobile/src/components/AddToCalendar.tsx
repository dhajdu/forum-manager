import { createEventInCalendarAsync } from "expo-calendar/legacy";
import { Platform } from "react-native";
import type { Meeting } from "@shared/forum";
import { Button } from "./ui";

/** Opens the system "new event" screen (iOS sheet, Android calendar app) prefilled with the forum. Nothing is written without the member's tap. */
export function AddToCalendar({ meeting, small }: { meeting: Meeting; small?: boolean }) {
  if (Platform.OS === "web" || !meeting.starts_at) return null;
  const start = new Date(meeting.starts_at);
  return (
    <Button
      ghost
      small={small}
      label="Add to calendar"
      onPress={() =>
        createEventInCalendarAsync({
          title: "Forum Manager",
          startDate: start,
          endDate: new Date(start.getTime() + 3 * 3_600_000),
          location: meeting.place ?? undefined,
        }).catch(() => {})
      }
    />
  );
}

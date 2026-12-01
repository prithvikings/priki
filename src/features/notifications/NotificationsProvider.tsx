import { createContext, useCallback, useContext, useMemo, useState, type PropsWithChildren } from "react";

export type NotificationKind = "daily-us" | "meeting" | "note" | "memory" | "affection";
export type AppNotification = {
  id: string;
  kind: NotificationKind;
  title: string;
  message: string;
  timeLabel: string;
  createdAt: string;
  read: boolean;
};

const initialNotifications: AppNotification[] = [
  { id: "notification-1", kind: "daily-us", title: "Sam answered today's question", message: "Your Daily Us answer is ready to be revealed together.", timeLabel: "10 min ago", createdAt: "2026-12-01T15:30:00+05:30", read: false },
  { id: "notification-2", kind: "meeting", title: "Your next hello is getting closer", message: "22 days until you meet in Jalandhar. A little more patience.", timeLabel: "2 hours ago", createdAt: "2026-12-01T13:40:00+05:30", read: false },
  { id: "notification-3", kind: "note", title: "A little love note", message: "Sam left a note for you. Open Love Notes when you have a moment.", timeLabel: "Yesterday", createdAt: "2026-11-30T18:15:00+05:30", read: false },
  { id: "notification-4", kind: "memory", title: "A moment worth keeping", message: "A new memory was added to your little collection.", timeLabel: "Yesterday", createdAt: "2026-11-30T12:20:00+05:30", read: true },
  { id: "notification-5", kind: "affection", title: "A tiny reminder of love", message: "There is a new reason in your reasons jar.", timeLabel: "2 days ago", createdAt: "2026-11-29T10:00:00+05:30", read: true },
];

type NotificationsContextValue = {
  notifications: AppNotification[];
  unreadCount: number;
  markAsRead: (id: string) => void;
  markAllAsRead: () => void;
  clearAll: () => void;
};

const NotificationsContext = createContext<NotificationsContextValue | null>(null);

export function NotificationsProvider({ children }: PropsWithChildren) {
  const [notifications, setNotifications] = useState(initialNotifications);

  const markAsRead = useCallback((id: string) => {
    setNotifications((current) => current.map((item) => item.id === id ? { ...item, read: true } : item));
  }, []);

  const markAllAsRead = useCallback(() => {
    setNotifications((current) => current.map((item) => ({ ...item, read: true })));
  }, []);

  const clearAll = useCallback(() => setNotifications([]), []);

  const value = useMemo(() => ({
    notifications,
    unreadCount: notifications.filter((item) => !item.read).length,
    markAsRead,
    markAllAsRead,
    clearAll,
  }), [notifications, markAsRead, markAllAsRead, clearAll]);

  return <NotificationsContext.Provider value={value}>{children}</NotificationsContext.Provider>;
}

export function useNotifications() {
  const context = useContext(NotificationsContext);
  if (!context) throw new Error("useNotifications must be used within NotificationsProvider");
  return context;
}

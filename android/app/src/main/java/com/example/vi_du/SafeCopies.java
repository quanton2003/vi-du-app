package com.example.vi_du;

import java.io.IOException;
import java.util.Arrays;

/** Storage-provider independent two-slot rotation. Never truncate the only good copy. */
public final class SafeCopies {
    public static final String LIVE = "vidu_backup.json";
    public static final String PREVIOUS = "vidu_backup_previous.json";

    public interface Folder {
        byte[] read(String name) throws IOException;
        void write(String name, byte[] data) throws IOException;
        boolean valid(byte[] data);
    }

    private static void verified(Folder f, String name, byte[] data) throws IOException {
        f.write(name, data);
        if (!Arrays.equals(data, f.read(name))) throw new IOException("Readback failed");
    }

    public static void rotate(Folder f, byte[] next) throws IOException {
        if (!f.valid(next)) throw new IOException("Invalid candidate");
        byte[] old = f.read(LIVE);
        if (Arrays.equals(next, old)) return;
        boolean good = old != null && f.valid(old);
        if (good) {
            verified(f, PREVIOUS, old);
        } else if (old != null) {
            byte[] spare = f.read(PREVIOUS);
            if (spare == null || !f.valid(spare)) throw new IOException("Inspect damaged backups first");
        }
        try {
            verified(f, LIVE, next);
        } catch (IOException failure) {
            if (good) {
                try { verified(f, LIVE, old); }
                catch (IOException restore) { failure.addSuppressed(restore); }
            }
            throw failure;
        }
    }
    private SafeCopies() {}
}

package io.github.linming_xhl.bilifox;

import android.util.Base64;

import java.io.File;
import java.io.FileOutputStream;
import java.io.FileInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.TreeSet;
import java.util.Arrays;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509TrustManager;

/** Export the platform trust managers' CA certificates for FFmpeg's TLS backend. */
final class MpvTrustStore {
    private MpvTrustStore() {}

    static synchronized String export(File cacheDirectory) throws Exception {
        TrustManagerFactory factory = TrustManagerFactory.getInstance(
                TrustManagerFactory.getDefaultAlgorithm());
        factory.init((KeyStore) null);
        TreeSet<String> roots = new TreeSet<>();
        for (TrustManager manager : factory.getTrustManagers()) {
            if (!(manager instanceof X509TrustManager)) continue;
            for (X509Certificate certificate :
                    ((X509TrustManager) manager).getAcceptedIssuers()) {
                roots.add(Base64.encodeToString(certificate.getEncoded(), Base64.NO_WRAP));
            }
        }
        if (roots.isEmpty()) {
            throw new IOException("Android trust store has no accepted issuers");
        }

        StringBuilder pem = new StringBuilder();
        for (String root : roots) {
            pem.append("-----BEGIN CERTIFICATE-----\n");
            for (int i = 0; i < root.length(); i += 64) {
                pem.append(root, i, Math.min(i + 64, root.length())).append('\n');
            }
            pem.append("-----END CERTIFICATE-----\n");
        }
        byte[] bytes = pem.toString().getBytes(StandardCharsets.US_ASCII);
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(bytes);
        StringBuilder hash = new StringBuilder(64);
        for (byte value : digest) hash.append(String.format("%02x", value & 0xff));

        // The app-private content-addressed cache keeps the path immutable for
        // active players. A changed Android trust store gets a different path.
        File bundle = new File(cacheDirectory, "mpv-ca-" + hash + ".pem");
        if (bundle.isFile() && bundle.length() == bytes.length) {
            MessageDigest existing = MessageDigest.getInstance("SHA-256");
            try (FileInputStream stream = new FileInputStream(bundle)) {
                byte[] buffer = new byte[8192];
                int count;
                while ((count = stream.read(buffer)) != -1) {
                    existing.update(buffer, 0, count);
                }
            }
            if (Arrays.equals(existing.digest(), digest)) {
                return bundle.getAbsolutePath();
            }
        }
        File temporary = File.createTempFile("mpv-ca-", ".tmp", cacheDirectory);
        try {
            try (FileOutputStream stream = new FileOutputStream(temporary)) {
                stream.write(bytes);
                stream.getFD().sync();
            }
            if (!temporary.renameTo(bundle)) {
                throw new IOException("Unable to atomically install mpv trust bundle");
            }
            return bundle.getAbsolutePath();
        } finally {
            temporary.delete();
        }
    }
}

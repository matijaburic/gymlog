import com.android.apksig.ApkVerifier;
import java.io.File;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.HexFormat;
import java.util.List;

/** Verifies the pilot APK with Android's own verifier, not its CLI display text. */
final class VerifyPilotApk {
    public static void main(String[] args) throws Exception {
        if (args.length != 2 || !args[1].matches("[0-9a-f]{64}")) {
            throw new IllegalArgumentException("Expected APK path and approved SHA-256.");
        }

        // Do not override the APK's supported Android API range.
        ApkVerifier.Result result = new ApkVerifier.Builder(new File(args[0])).build().verify();
        if (!result.isVerified()) {
            throw new SecurityException("APK signature did not verify; refusing artifact upload.");
        }

        List<X509Certificate> signers = result.getSignerCertificates();
        System.out.println("Verified APK signer count: " + signers.size());
        var lineage = result.getSigningCertificateLineage();
        if (signers.size() != 1
                || result.getV1SchemeSigners().size() > 1
                || result.getV2SchemeSigners().size() > 1
                || result.getV3SchemeSigners().size() > 1
                || !result.getV31SchemeSigners().isEmpty()
                || (lineage != null && lineage.getCertificatesInLineage().size() > 1)) {
            throw new SecurityException("Unexpected multiple or rotated signers; refusing artifact upload.");
        }

        String digest = HexFormat.of().formatHex(
                MessageDigest.getInstance("SHA-256").digest(signers.get(0).getEncoded()));
        System.out.println("APK signer certificate SHA-256: " + digest);
        if (!digest.equals(args[1])) {
            throw new SecurityException("APK signer differs from approved certificate; refusing artifact upload.");
        }
        System.out.println("Verified approved pilot APK signer SHA-256: " + digest);
    }
}

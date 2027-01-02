// Would an installed Buddy that trusts this public key accept this update?
//   node scripts/check-update-signature.mjs <public key> <file.sig> <file>     exits 0 for yes, 1 for no
// The same check the updater makes (minisign, prehashed). Uses nothing secret.
import { createHash, createPublicKey, verify } from 'node:crypto';
import { readFileSync } from 'node:fs';
const [publicKey, sigFile, file] = process.argv.slice(2);
const secondLine = (b64) => Buffer.from(Buffer.from(b64.trim(), 'base64').toString('utf8').split('\n')[1].trim(), 'base64');
let good = false;
try {
  const pub = secondLine(publicKey);
  const sig = secondLine(readFileSync(sigFile, 'utf8'));
  const data = readFileSync(file);
  const key = createPublicKey({ key: Buffer.concat([Buffer.from('302a300506032b6570032100', 'hex'), pub.subarray(10, 42)]), format: 'der', type: 'spki' });
  const message = sig.subarray(0, 2).toString() === 'ED' ? createHash('blake2b512').update(data).digest() : data;
  good = pub.subarray(2, 10).equals(sig.subarray(2, 10)) && verify(null, message, key, sig.subarray(10, 74));
} catch { good = false; }
console.log(good ? 'Installed Buddy apps will accept this update.' : 'Installed Buddy apps would REFUSE this update.');
process.exit(good ? 0 : 1);

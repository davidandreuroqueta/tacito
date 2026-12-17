const REVISION = "35156454d1a39de06863303dd209fd2bed6ee079";
const FILE = "ggml-parakeet-tdt-0.6b-v3-q4_0.bin";

export const MODEL = {
  engine: "parakeet-tdt-0.6b-v3-q4_0",
  path: `models/${FILE}`,
  url: `https://huggingface.co/ggml-org/parakeet-GGUF/resolve/${REVISION}/${FILE}`,
  bytes: 355_615_679,
  sha256: "aa7fe2f5fb47d863ca23e8b1d490632d63a2599f515268b6d6bd656158dad45e",
};

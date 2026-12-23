export default function () {
  this.route("apim");
  this.route("apim-reference", { path: "/apim/reference" });
  this.route("apim-reference-api", { path: "/apim/reference/:api" });
  this.route("apim-reference-endpoint", {
    path: "/apim/reference/:api/:endpoint",
  });
}

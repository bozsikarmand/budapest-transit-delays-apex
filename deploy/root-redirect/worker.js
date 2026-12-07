// The ORDS host answers 404 on "/"; send visitors of the bare domain to the app.
// The route covers only the root path, so every other request goes to the origin unchanged.
export default {
  fetch(request) {
    const url = new URL(request.url);
    url.pathname = "/ords/r/kfg/kesfig/";
    return Response.redirect(url.toString(), 302);
  },
};

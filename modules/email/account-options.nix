# What it takes to send from one address: the default account and each of email.accounts.
{ lib }:
{
  fromAddress = lib.mkOption {
    description = "The 'from' address";
    type = lib.types.nonEmptyStr;
    example = "john@example.com";
  };
  smtpServer = lib.mkOption {
    description = "The SMTP server address";
    type = lib.types.nonEmptyStr;
    example = "smtp.example.com";
  };
  smtpPort = lib.mkOption {
    type = lib.types.int;
    default = 587;
    description = "SMTP server port";
  };
  smtpUsername = lib.mkOption {
    description = "The SMTP username";
    type = lib.types.nonEmptyStr;
    example = "john@example.com";
  };
  smtpPasswordPath = lib.mkOption {
    description = ''
      Path to the secret containing SMTP password. Expected content:

          <password, followed by a newline; with gmail an app specific password, see https://myaccount.google.com/apppasswords>
    '';
    type = lib.types.path;
    example = "/run/secrets/smtp-password";
  };
}

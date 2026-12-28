from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import transaction
from rest_framework import serializers


from backend.accounts.models import Profile, USERNAME_MAX_LENGTH
from backend.accounts.services import validate_username_value

User = get_user_model()


class SignupSerializer(serializers.ModelSerializer):
    # Override username without default UniqueValidator so we can handle unverified re-signups
    username = serializers.CharField(max_length=USERNAME_MAX_LENGTH)
    email = serializers.EmailField(required=True)
    password = serializers.CharField(write_only=True, min_length=8)
    confirm_password = serializers.CharField(write_only=True)

    class Meta:
        model = User
        fields = (
            "username",
            "email",
            "password",
            "confirm_password",
            "first_name",
            "last_name",
        )

    def validate(self, attrs):
        if attrs.get("password") != attrs.get("confirm_password"):
            raise serializers.ValidationError({"password": "Passwords must match."})

        try:
            username = validate_username_value(attrs.get("username", ""))
        except ValueError as exc:
            raise serializers.ValidationError({"username": str(exc)})

        email = attrs.get("email", "").strip()

        # Reject any existing user (active or unverified) to prevent unauthenticated account overwrite.
        if User.objects.filter(username__iexact=username).exists():
            raise serializers.ValidationError({"username": "A user with that username already exists."})

        if User.objects.filter(email__iexact=email).exists():
            raise serializers.ValidationError({
                "email": "An account with this email already exists. Please sign in or use 'Resend OTP' to verify."
            })

        pwd = attrs.get("password")
        if pwd:
            try:
                validate_password(pwd)
            except DjangoValidationError as exc:
                raise serializers.ValidationError({"password": list(exc.messages)})

        attrs["username"] = username
        attrs["email"] = email
        return attrs

    def create(self, validated_data):
        validated_data.pop("confirm_password", None)
        password = validated_data.pop("password")

        with transaction.atomic():
            user = User.objects.create_user(
                username=validated_data["username"],
                email=validated_data["email"],
                password=password,
                first_name=validated_data.get("first_name", ""),
                last_name=validated_data.get("last_name", ""),
                is_active=False,
            )
            Profile.objects.create(user=user, email_verified=False, token_version=1)
        return user


class AdminUserCreateSerializer(SignupSerializer):
    role = serializers.CharField(required=False, default="User")

    class Meta(SignupSerializer.Meta):
        fields = SignupSerializer.Meta.fields + ("role",)

    def validate_role(self, value):
        normalized = str(value or "User").strip().lower()
        if normalized == "admin":
            return "Admin"
        if normalized == "user":
            return "User"
        raise serializers.ValidationError("Role must be either 'Admin' or 'User'.")

    def create(self, validated_data):
        role = validated_data.pop("role", "User")
        with transaction.atomic():
            user = super().create(validated_data)
            user.is_active = True
            user.is_staff = role == "Admin"
            user.save(update_fields=["is_active", "is_staff"])
            Profile.objects.update_or_create(user=user, defaults={"email_verified": True})
        return user


class UserSerializer(serializers.ModelSerializer):
    role = serializers.SerializerMethodField()
    full_name = serializers.SerializerMethodField()
    email_verified = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = (
            "id",
            "username",
            "email",
            "first_name",
            "last_name",
            "full_name",
            "role",
            "is_active",
            "date_joined",
            "last_login",
            "email_verified",
            "is_staff",
        )
        read_only_fields = ("id", "username", "date_joined", "last_login")

    def validate(self, attrs):
        request = self.context.get("request")
        actor = getattr(request, "user", None)
        instance = self.instance

        if instance is not None and actor is not None and actor.is_authenticated:
            # Prevent non-superusers from modifying superusers or changing staff privileges.
            if not actor.is_superuser:
                if instance.is_superuser:
                    raise serializers.ValidationError("Only a superuser can modify a superuser account.")
                if "is_staff" in attrs and attrs["is_staff"] != instance.is_staff:
                    raise serializers.ValidationError({"is_staff": "Only a superuser can change admin privileges."})
            if instance.id == actor.id and attrs.get("is_active") is False:
                raise serializers.ValidationError({"is_active": "You cannot deactivate your own active account."})
            if instance.id == actor.id and "is_staff" in attrs and attrs["is_staff"] is False:
                raise serializers.ValidationError({"is_staff": "You cannot remove your own admin privileges."})

        return attrs

    def get_role(self, obj) -> str:
        return "admin" if obj.is_staff else "user"

    def get_full_name(self, obj) -> str:
        return f"{obj.first_name} {obj.last_name}".strip()

    def get_email_verified(self, obj) -> bool:
        try:
            return obj.profile.email_verified
        except (AttributeError, Profile.DoesNotExist):
            return False
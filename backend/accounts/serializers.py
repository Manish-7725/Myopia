from django.contrib.auth import get_user_model
from rest_framework import serializers
from rest_framework_simplejwt.serializers import TokenObtainPairSerializer
from django.core.exceptions import ValidationError as DjangoValidationError
from django.contrib.auth.password_validation import validate_password
from backend.accounts.models import Profile
from django.db import transaction

User = get_user_model()

class MyTokenObtainPairSerializer(TokenObtainPairSerializer):
    @classmethod
    def get_token(cls, user):
        token = super().get_token(user)
        return token
        
    def validate(self, attrs):
        username = attrs.get(self.username_field)
        password = attrs.get("password")

        if username and password:
            user = User.objects.filter(**{self.username_field: username}).first()
            if not user:
                from rest_framework.exceptions import AuthenticationFailed
                raise AuthenticationFailed("user/Admin not found")
            
            if not user.check_password(password):
                from rest_framework.exceptions import AuthenticationFailed
                raise AuthenticationFailed("password does not match")
                
            if not user.is_active:
                from rest_framework.exceptions import AuthenticationFailed
                raise AuthenticationFailed("inactive in status")

        data = super().validate(attrs)
        return data

class SignupSerializer(serializers.ModelSerializer):
    class Meta:
        model = User
        fields = ['username', 'password', 'email', 'first_name', 'last_name']
        extra_kwargs = {'password': {'write_only': True}}
    
    def validate_password(self, value):
        validate_password(value)
        return value
    
    def create(self, validated_data):
        with transaction.atomic():
            user = User.objects.create_user(**validated_data)
            Profile.objects.create(user=user)
        return user

class UserSerializer(serializers.ModelSerializer):
    email_verified = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = ['id', 'username', 'email', 'first_name', 'last_name', 'is_active', 'is_staff', 'date_joined', 'email_verified']

    def get_email_verified(self, obj):
        try:
            return obj.profile.email_verified
        except (AttributeError, Profile.DoesNotExist):
            return False
